#!/usr/bin/env bash
# CI: checks ftp-sync.sh against a local pure-ftpd that, like ftpupload.net, accepts
# only TLS (control and data) with a certificate the client verifies:
#   1. first deploy: the server ends up with exactly the package;
#   2. second deploy: only what changed is uploaded (also a change that keeps the
#      size), removed files are deleted, a file lost on the server is uploaded
#      again by the final check, what the site wrote by itself is kept;
#   3. connection dropped in the middle of a first deploy (server restarted): the
#      upload resumes and ends with exactly the package;
#   4. first deploy stopped for good (server down): the next deploy uploads only
#      what is still missing.
# Works on a COPY of the package. Needs lftp, pure-ftpd, openssl and root (sudo
# in CI) to start pure-ftpd.
#
# Usage: deploy/infinityfree/ci-ftp-sync.sh build/infinityfree
set -euo pipefail

PACKAGE="$(cd "${1:?Cartella del pacchetto, es. build/infinityfree}" && pwd)"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo
PORT=2121

WORK="$(mktemp -d)"
chmod 755 "${WORK}"
FTP_ROOT="${WORK}/ftp"
mkdir -p "${FTP_ROOT}/htdocs" "${FTP_ROOT}/fresh/htdocs" "${FTP_ROOT}/stopped/htdocs"
PKG="${WORK}/package"
mkdir -p "${PKG}"
cp -a "${PACKAGE}/." "${PKG}/"

# Files on the server belong to the user running this script (pure-ftpd refuses root).
if [ "$(id -u)" -eq 0 ]; then FTP_UID=65534; FTP_GID=65534; else FTP_UID="$(id -u)"; FTP_GID="$(id -g)"; fi
${SUDO} chown -R "${FTP_UID}:${FTP_GID}" "${FTP_ROOT}"

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost \
  -addext subjectAltName=DNS:localhost \
  -keyout "${WORK}/key.pem" -out "${WORK}/cert.pem" 2> /dev/null
PASSWORD="ci-$(openssl rand -hex 12)"
printf '%s\n%s\n' "${PASSWORD}" "${PASSWORD}" \
  | ${SUDO} pure-pw useradd edison -u "${FTP_UID}" -g "${FTP_GID}" -d "${FTP_ROOT}" \
    -f "${WORK}/pureftpd.passwd" > /dev/null
${SUDO} pure-pw mkdb "${WORK}/pureftpd.pdb" -f "${WORK}/pureftpd.passwd"

start_ftp() {
  # --tls=3: TLS required on control and data connections; -C: connections per IP.
  ${SUDO} pure-ftpd -S "127.0.0.1,${PORT}" -l "puredb:${WORK}/pureftpd.pdb" -E -A -H \
    --tls=3 -2 "${WORK}/cert.pem,${WORK}/key.pem" -p 30000:30099 -c 50 -C 20 -B
  for _ in $(seq 1 50); do
    (exec 3<> "/dev/tcp/127.0.0.1/${PORT}") 2> /dev/null && return 0
    sleep 0.1
  done
  echo "pure-ftpd non parte" >&2
  exit 1
}
stop_ftp() { ${SUDO} pkill -x pure-ftpd || true; }
cleanup() {
  stop_ftp
  ${SUDO} rm -rf "${WORK}"
}
trap cleanup EXIT

sync() {
  FTP_HOST=localhost FTP_PORT="${PORT}" FTP_USER=edison FTP_PASSWORD="${PASSWORD}" \
    FTP_CA_FILE="${WORK}/cert.pem" FTP_ATTEMPTS="${ATTEMPTS:-2}" \
    "${HERE}/ftp-sync.sh" "${PKG}" | tee "${WORK}/sync.log" | grep -v '^Transferring\|^Making directory'
}
fail() { echo "ERRORE: $*" >&2; exit 1; }
# The server holds exactly the files of the package, same content (plus the manifest
# and what the site wrote). Empty folders do not count: only files are uploaded.
same_as_package() {
  local remote="$1"
  (cd "${PKG}" && find . -type f -print0 | sort -z | xargs -0 sha256sum) > "${WORK}/expected"
  (cd "${remote}" && find . -type f ! -path ./storage/deploy-manifest.txt ! -path ./storage/framework/app.key \
    ! -path ./storage/logs/laravel.log ! -path ./bootstrap/cache/config.php -print0 \
    | sort -z | xargs -0 sha256sum) > "${WORK}/actual"
  diff "${WORK}/expected" "${WORK}/actual" || fail "${remote} diverso dal pacchetto"
}

# Thresholds relative to the package size, so the checks also work on a small one.
total="$(find "${PKG}" -type f | wc -l)"
early=$((total / 20 > 20 ? total / 20 : 20))
batch=$((total / 8 > 20 ? total / 8 : 20))

start_ftp

echo "==> 1. Primo deploy"
sync
same_as_package "${FTP_ROOT}/htdocs"
[ -f "${FTP_ROOT}/htdocs/storage/deploy-manifest.txt" ] || fail "manifest mancante"
echo "OK: il server contiene il pacchetto"

echo "==> 2. Secondo deploy: solo le modifiche, i file del sito restano"
# What the site writes by itself on the server.
${SUDO} sh -c "echo base64:chiave > '${FTP_ROOT}/htdocs/storage/framework/app.key'
  echo log > '${FTP_ROOT}/htdocs/storage/logs/laravel.log'
  echo '<?php return [];' > '${FTP_ROOT}/htdocs/bootstrap/cache/config.php'"
# Same size, different content: only the hash can tell.
target="config/app.php"
sed -i '0,/a/s//b/' "${PKG}/${target}"
echo "nuovo" > "${PKG}/public/nuovo-file.txt"
removed="$(cd "${PKG}" && find app -type f -name '*.php' | sort | sed -n 1p)"
rm "${PKG}/${removed}"
# Removed from the package and already gone from the server (interrupted deploy).
gone="$(cd "${PKG}" && find app -type f -name '*.php' | sort | tail -1)"
rm "${PKG}/${gone}"
${SUDO} rm "${FTP_ROOT}/htdocs/${gone}"
sed -i -E "s/^EDISON_DEPLOY_ID=.*/EDISON_DEPLOY_ID='ci-secondo'/" "${PKG}/.env"
# Unchanged in the package but lost on the server: the final check uploads it again.
lost="$(cd "${PKG}" && find vendor -type f -name '*.php' | sort | sed -n 1p)"
${SUDO} rm "${FTP_ROOT}/htdocs/${lost}"
sync
grep -q 'file mancanti o diversi ricaricati: 1$' "${WORK}/sync.log" || fail "il file perso non è stato ricaricato"
grep -q 'da caricare: 2, da eliminare: 2' "${WORK}/sync.log" || fail "attesi 2 file da caricare e 2 da eliminare"
same_as_package "${FTP_ROOT}/htdocs"
[ ! -e "${FTP_ROOT}/htdocs/${removed}" ] || fail "${removed} non eliminato"
grep -q 'ci-secondo' "${FTP_ROOT}/htdocs/.env" || fail ".env non aggiornato"
grep -q chiave "${FTP_ROOT}/htdocs/storage/framework/app.key" || fail "chiave del sito persa"
[ -f "${FTP_ROOT}/htdocs/storage/logs/laravel.log" ] || fail "log del sito perso"
[ -f "${FTP_ROOT}/htdocs/bootstrap/cache/config.php" ] || fail "cache del sito persa"
echo "OK: caricate solo le modifiche, file del sito conservati"

echo "==> 3. Connessione interrotta a metà del primo deploy"
(
  FTP_REMOTE_DIR=fresh/htdocs FTP_BATCH="${batch}" ATTEMPTS=4 sync > /dev/null
) &
syncer=$!
# Restart the server as soon as part of the package is on it.
for _ in $(seq 1 600); do
  [ "$(find "${FTP_ROOT}/fresh/htdocs" -type f | wc -l)" -ge "${early}" ] && break
  sleep 0.2
done
stop_ftp
uploaded="$(find "${FTP_ROOT}/fresh/htdocs" -type f | wc -l)"
echo "    server fermato con ${uploaded} file su ${total} caricati"
[ "${uploaded}" -lt "${total}" ] || fail "interruzione arrivata a caricamento finito"
sleep 3
start_ftp
wait "${syncer}" || fail "il deploy non si è ripreso dopo l'interruzione"
same_as_package "${FTP_ROOT}/fresh/htdocs"
echo "OK: il caricamento è ripreso ed è completo"

echo "==> 4. Deploy fermato del tutto: il successivo carica solo ciò che manca"
(
  FTP_REMOTE_DIR=stopped/htdocs FTP_BATCH="${batch}" ATTEMPTS=1 sync > /dev/null 2>&1
) &
syncer=$!
# Stop the server for good once at least one batch is recorded in the manifest.
for _ in $(seq 1 600); do
  [ -f "${FTP_ROOT}/stopped/htdocs/storage/deploy-manifest.txt" ] && break
  sleep 0.2
done
stop_ftp
if wait "${syncer}"; then fail "il deploy doveva fallire a server spento"; fi
start_ftp
FTP_REMOTE_DIR=stopped/htdocs sync
todo="$(grep -oP 'da caricare: \K[0-9]+' "${WORK}/sync.log")"
echo "    il secondo tentativo ha caricato ${todo} file su ${total}"
[ "${todo}" -lt "${total}" ] || fail "il secondo tentativo ha ricaricato tutto"
same_as_package "${FTP_ROOT}/stopped/htdocs"
echo "OK: ripreso dal punto in cui si era fermato"
