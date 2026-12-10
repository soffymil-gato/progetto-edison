#!/usr/bin/env bash
# Builds the Altervista PREVIEW package: a folder (and a zip) to upload as-is to
# the root of an Altervista site. No SSH, Composer or artisan run on Altervista,
# so everything happens here: PHP dependencies, compiled assets and a SQLite
# database already migrated, with the demo accounts.
#
# Usage:
#   PREVIEW_PASSWORD='...' APP_URL='https://<nome>.altervista.org' deploy/altervista/build.sh
#
# Optional variables:
#   OUTPUT_DIR   destination folder (default: build/altervista)
#   APP_KEY      application key (default: generated for this build)
#   SKIP_ZIP=1   do not create the zip next to the folder
#
# The package contains secrets (.env with APP_KEY, password hashes of the demo
# accounts): never commit it and never publish it as a CI artifact.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HERE="${ROOT}/deploy/altervista"
OUTPUT_DIR="${OUTPUT_DIR:-${ROOT}/build/altervista}"

: "${PREVIEW_PASSWORD:?PREVIEW_PASSWORD mancante: password degli account demo (almeno 12 caratteri).}"
: "${APP_URL:?APP_URL mancante: indirizzo del sito, es. https://nomesito.altervista.org}"
if [ "${#PREVIEW_PASSWORD}" -lt 12 ]; then
  echo "PREVIEW_PASSWORD deve avere almeno 12 caratteri." >&2
  exit 1
fi
case "${OUTPUT_DIR}" in
  "${ROOT}" | "${ROOT}/" | / | "") echo "OUTPUT_DIR non valido: ${OUTPUT_DIR}" >&2; exit 1 ;;
esac

APP_KEY="${APP_KEY:-base64:$(php -r 'echo base64_encode(random_bytes(32));')}"

echo "==> Asset frontend"
cd "${ROOT}"
[ -d node_modules ] || npm ci --no-audit --no-fund
npm run build:client

echo "==> Copia dei file del repository in ${OUTPUT_DIR}"
rm -rf "${OUTPUT_DIR}"
mkdir -p "${OUTPUT_DIR}"
git -C "${ROOT}" ls-files -z | tar --null -T - -cf - | tar -xf - -C "${OUTPUT_DIR}"
cp -R "${ROOT}/public/build" "${OUTPUT_DIR}/public/build"

cd "${OUTPUT_DIR}"
# Only what runs on the server: no sources already compiled, tests, tooling or docs.
rm -rf .github docker docs tests deploy resources/js resources/css \
  .dockerignore .editorconfig .env.example .env.testing.example .gitattributes .npmrc .prettierrc.json \
  eslint.config.js package.json package-lock.json phpstan.neon phpunit.xml playwright.config.ts \
  render.yaml tsconfig.json vite.config.ts README.md

echo "==> Dipendenze PHP (senza quelle di sviluppo)"
composer install --no-dev --optimize-autoloader --no-interaction --no-progress --prefer-dist
# If Composer had to fall back to git clones, drop their history: thousands of useless files to upload.
find vendor -type d -name .git -prune -exec rm -rf {} +

echo "==> Configurazione (.env)"
cat > .env <<ENV
# Generato da deploy/altervista/build.sh — ANTEPRIMA con dati dimostrativi.
APP_NAME=Edison
APP_ENV=preview
APP_KEY=${APP_KEY}
APP_DEBUG=false
APP_URL=${APP_URL}
APP_TIMEZONE=UTC
APP_LOCALE=it
APP_FALLBACK_LOCALE=it

EDISON_PREVIEW=true
# Altervista termina HTTPS su un proxy: serve a riconoscere le richieste HTTPS.
TRUSTED_PROXIES=*

# SQLite in database/preview.sqlite (percorso predefinito della connessione).
DB_CONNECTION=sqlite

SESSION_DRIVER=database
SESSION_ENCRYPT=true
SESSION_SECURE_COOKIE=true
SESSION_SAME_SITE=lax
CACHE_STORE=database
QUEUE_CONNECTION=sync
FILESYSTEM_DISK=local

LOG_CHANNEL=single
LOG_LEVEL=warning

# Le email non partono: finiscono in storage/logs/laravel.log.
MAIL_MAILER=log
MAIL_FROM_ADDRESS=anteprima@example.test
MAIL_FROM_NAME=Edison
ENV

echo "==> Database SQLite con gli account demo"
rm -f database/preview.sqlite
touch database/preview.sqlite
php artisan migrate --force --no-interaction
PREVIEW_PASSWORD="${PREVIEW_PASSWORD}" php artisan db:seed --class=PreviewSeeder --force --no-interaction
# shellcheck disable=SC2016 # PHP code, not shell.
php -r '$db = new PDO("sqlite:database/preview.sqlite"); $db->exec("VACUUM");'

# No config/route/view cache: they would contain the absolute paths of this machine,
# not those of Altervista. Remove whatever the commands above produced.
rm -f bootstrap/cache/config.php bootstrap/cache/routes-*.php bootstrap/cache/events.php
find storage/logs storage/framework/views storage/framework/sessions storage/framework/cache \
  -type f ! -name .gitignore -delete

echo "==> Protezioni per Altervista (.htaccess)"
cp "${HERE}/root.htaccess" .htaccess
for dir in app bootstrap config database lang resources routes storage vendor; do
  cp "${HERE}/deny.htaccess" "${dir}/.htaccess"
done

find . -type d -exec chmod 755 {} +
find . -type f -exec chmod 644 {} +

if [ "${SKIP_ZIP:-0}" != "1" ] && command -v zip > /dev/null; then
  rm -f "${OUTPUT_DIR}.zip"
  zip -qr "${OUTPUT_DIR}.zip" .
  echo "==> Pacchetto: ${OUTPUT_DIR} e ${OUTPUT_DIR}.zip"
else
  echo "==> Pacchetto: ${OUTPUT_DIR}"
fi
