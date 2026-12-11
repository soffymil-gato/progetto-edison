#!/usr/bin/env bash
# CI: serves a COPY of the package with php:8.3-apache (document root = package
# root, .htaccess enabled, pdo_mysql, no intl: close to InfinityFree) and a
# MariaDB container, then:
#   1. runs smoke-test.sh: the first request applies migrations and demo accounts;
#   2. simulates a second deploy (new EDISON_DEPLOY_ID) and checks that the data
#      written so far is kept.
# The package itself is left untouched.
#
# Usage: PREVIEW_PASSWORD='...' deploy/infinityfree/ci-smoke.sh build/infinityfree
set -euo pipefail

PACKAGE="${1:?Cartella del pacchetto, es. build/infinityfree}"
: "${PREVIEW_PASSWORD:?PREVIEW_PASSWORD mancante}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NET=edison-smoke
DB=edison-smoke-db
WEB=edison-smoke-web
DB_PASSWORD="ci-$(openssl rand -hex 12)"

WORK="$(mktemp -d)"
cp -a "${PACKAGE}/." "${WORK}/"
# Same package, test database.
sed -i -E \
  -e "s|^DB_HOST=.*|DB_HOST='${DB}'|" \
  -e "s|^DB_DATABASE=.*|DB_DATABASE='edison'|" \
  -e "s|^DB_USERNAME=.*|DB_USERNAME='edison'|" \
  -e "s|^DB_PASSWORD=.*|DB_PASSWORD='${DB_PASSWORD}'|" \
  -e "s|^PREVIEW_PASSWORD=.*|PREVIEW_PASSWORD='${PREVIEW_PASSWORD}'|" \
  "${WORK}/.env"
# On InfinityFree, ftp-sync.sh leaves its manifest here: smoke-test.sh checks it is not served.
(cd "${WORK}" && sha256sum public/index.php artisan) > "${WORK}/storage/deploy-manifest.txt"
# Apache runs as www-data inside the container: it must write cache, logs and the deploy marker.
chmod -R a+rwX "${WORK}/storage" "${WORK}/bootstrap/cache"

cleanup() {
  docker logs "${WEB}" 2>&1 | tail -20 || true
  if [ -f "${WORK}/storage/logs/laravel.log" ]; then
    echo "--- storage/logs/laravel.log"
    tail -40 "${WORK}/storage/logs/laravel.log"
  fi
  docker rm -f "${WEB}" "${DB}" > /dev/null 2>&1 || true
  docker network rm "${NET}" > /dev/null 2>&1 || true
  rm -rf "${WORK}"
}
trap cleanup EXIT

docker network create "${NET}" > /dev/null
docker run -d --name "${DB}" --network "${NET}" \
  -e MARIADB_DATABASE=edison -e MARIADB_USER=edison -e MARIADB_PASSWORD="${DB_PASSWORD}" \
  -e MARIADB_RANDOM_ROOT_PASSWORD=1 mariadb:11.4 > /dev/null

docker build -q -t edison-smoke-php - > /dev/null <<'DOCKERFILE'
FROM php:8.3-apache
RUN docker-php-ext-install pdo_mysql \
    && a2enmod rewrite \
    && sed -ri 's/AllowOverride None/AllowOverride All/' /etc/apache2/apache2.conf
DOCKERFILE

for i in $(seq 1 60); do
  docker exec "${DB}" healthcheck.sh --connect --innodb_initialized > /dev/null 2>&1 && break
  if [ "${i}" -eq 60 ]; then
    echo "MariaDB non risponde." >&2
    exit 1
  fi
  sleep 2
done

docker run -d --name "${WEB}" --network "${NET}" -p 8080:80 -v "${WORK}:/var/www/html" edison-smoke-php > /dev/null

# The first request applies the deploy (migrations, permissions, demo accounts).
for i in $(seq 1 30); do
  curl -fsS -H 'X-Forwarded-Proto: https' http://localhost:8080/up > /dev/null 2>&1 && break
  if [ "${i}" -eq 30 ]; then
    echo "Il sito non risponde." >&2
    exit 1
  fi
  sleep 2
done

"${HERE}/smoke-test.sh" http://localhost:8080

sql() { docker exec "${DB}" mariadb -uedison -p"${DB_PASSWORD}" edison -N -e "$1"; }

echo "==> Seconda pubblicazione simulata: i dati restano"
# Written by www-data with mode 0600: read it from inside the container.
server_key() { docker exec "${WEB}" cat /var/www/html/storage/framework/app.key; }
key_before="$(server_key)"
[ -n "${key_before}" ]
logins_before="$(sql "SELECT COUNT(*) FROM audit_logs")"
accounts_before="$(sql "SELECT COUNT(*) FROM staff_users")"
sed -i -E "s|^EDISON_DEPLOY_ID=.*|EDISON_DEPLOY_ID=ci-second-deploy|" "${WORK}/.env"
curl -fsS -H 'X-Forwarded-Proto: https' http://localhost:8080/up > /dev/null
applied="$(cat "${WORK}/storage/framework/deployed-id")"
logins_after="$(sql "SELECT COUNT(*) FROM audit_logs")"
accounts_after="$(sql "SELECT COUNT(*) FROM staff_users")"
echo "deploy applicato: ${applied}; registro attività: ${logins_before} -> ${logins_after}; utenti interni: ${accounts_before} -> ${accounts_after}"
[ "${applied}" = "ci-second-deploy" ]
[ "${logins_before}" -gt 0 ] && [ "${logins_after}" -ge "${logins_before}" ]
[ "${accounts_after}" -eq "${accounts_before}" ]
[ "$(server_key)" = "${key_before}" ]
"${HERE}/smoke-test.sh" http://localhost:8080 > /dev/null
echo "Dati e chiave applicativa conservati dopo la seconda pubblicazione."
