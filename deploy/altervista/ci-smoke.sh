#!/usr/bin/env bash
# CI: serves a COPY of the package with the official php:8.3-apache image
# (document root = package root, .htaccess enabled, no intl extension: close to
# Altervista) and runs smoke-test.sh against it. The package itself is left
# untouched, so the database uploaded afterwards has no test sessions or logins.
#
# Usage: PREVIEW_PASSWORD='...' deploy/altervista/ci-smoke.sh build/altervista
set -euo pipefail

PACKAGE="${1:?Cartella del pacchetto, es. build/altervista}"
: "${PREVIEW_PASSWORD:?PREVIEW_PASSWORD mancante}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME=edison-altervista-smoke

WORK="$(mktemp -d)"
cp -a "${PACKAGE}/." "${WORK}/"
# Apache runs as www-data inside the container: it must write sessions, cache and logs.
chmod -R a+rwX "${WORK}/database" "${WORK}/storage" "${WORK}/bootstrap/cache"

cleanup() {
  docker logs "${NAME}" 2>&1 | tail -30 || true
  if [ -f "${WORK}/storage/logs/laravel.log" ]; then
    echo "--- storage/logs/laravel.log"
    tail -40 "${WORK}/storage/logs/laravel.log"
  fi
  docker rm -f "${NAME}" > /dev/null 2>&1 || true
  rm -rf "${WORK}"
}
trap cleanup EXIT

docker run -d --name "${NAME}" -p 8080:80 -v "${WORK}:/var/www/html" php:8.3-apache \
  bash -c "a2enmod rewrite > /dev/null && sed -ri 's/AllowOverride None/AllowOverride All/' /etc/apache2/apache2.conf && exec apache2-foreground" \
  > /dev/null

for i in $(seq 1 30); do
  curl -fsS -H 'X-Forwarded-Proto: https' http://localhost:8080/up > /dev/null 2>&1 && break
  if [ "${i}" -eq 30 ]; then
    echo "Apache non risponde." >&2
    exit 1
  fi
  sleep 2
done

"${HERE}/smoke-test.sh" http://localhost:8080
