#!/usr/bin/env bash
# Builds the PREVIEW package for InfinityFree (free shared PHP hosting): a folder
# (and a zip) to upload as-is into htdocs/. InfinityFree has no SSH, Composer or
# artisan, so PHP dependencies and assets are prepared here. The MySQL database
# lives on InfinityFree and is never overwritten: on the first visit after each
# deploy the site applies migrations, permissions and demo accounts by itself
# (EDISON_AUTO_MIGRATE, see App\Support\DeployMigrator).
#
# Usage (all required):
#   APP_URL='https://nome.infinityfreeapp.com'
#   PREVIEW_PASSWORD='...'        demo accounts, at least 12 characters
#   DB_HOST='sqlNNN.infinityfree.com' DB_DATABASE='if0_..._edison'
#   DB_USERNAME='if0_...' DB_PASSWORD='...'
#   deploy/infinityfree/build.sh
#
# Optional: APP_KEY (default: none, the site generates its own key on the server
# and keeps it in storage, see App\Support\ServerKey), OUTPUT_DIR (default
# build/infinityfree), DEPLOY_ID (default: commit and time), SKIP_ZIP=1.
#
# The package contains secrets (.env): never commit it, never publish it as a
# CI artifact (the repository is public).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HERE="${ROOT}/deploy/infinityfree"
OUTPUT_DIR="${OUTPUT_DIR:-${ROOT}/build/infinityfree}"

for name in APP_URL PREVIEW_PASSWORD DB_HOST DB_DATABASE DB_USERNAME DB_PASSWORD; do
  if [ -z "${!name:-}" ]; then
    echo "Variabile mancante: ${name} (vedi docs/infinityfree.md)." >&2
    exit 1
  fi
done
if [ "${#PREVIEW_PASSWORD}" -lt 12 ]; then
  echo "PREVIEW_PASSWORD deve avere almeno 12 caratteri." >&2
  exit 1
fi
APP_KEY="${APP_KEY:-}"
case "${APP_KEY}" in '' | base64:*) ;; *) APP_KEY="base64:${APP_KEY}" ;; esac
case "${OUTPUT_DIR}" in
  "${ROOT}" | "${ROOT}/" | / | "") echo "OUTPUT_DIR non valido: ${OUTPUT_DIR}" >&2; exit 1 ;;
esac
DEPLOY_ID="${DEPLOY_ID:-$(git -C "${ROOT}" rev-parse --short=12 HEAD)-$(date -u +%Y%m%d%H%M%S)}"

# .env values are written between single quotes (taken literally, $ included):
# refuse the only characters that would break them.
for name in APP_URL PREVIEW_PASSWORD DB_HOST DB_DATABASE DB_USERNAME DB_PASSWORD; do
  case "${!name}" in
    *"'"* | *$'\n'*) echo "${name} non può contenere l'apostrofo (') o andare a capo." >&2; exit 1 ;;
  esac
done

echo "==> Asset frontend"
cd "${ROOT}"
[ -d node_modules ] || npm ci --no-audit --no-fund
npm run build:client

echo "==> Copia dei file del repository in ${OUTPUT_DIR}"
rm -rf "${OUTPUT_DIR}"
mkdir -p "${OUTPUT_DIR}"
# Tracked files plus new ones not committed yet (never ignored files such as .env or vendor/).
git -C "${ROOT}" ls-files -z --cached --others --exclude-standard \
  | tar --null --ignore-failed-read -T - -cf - 2> /dev/null | tar -xf - -C "${OUTPUT_DIR}"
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
# Generato da deploy/infinityfree/build.sh — ANTEPRIMA con dati dimostrativi.
APP_NAME=Edison
APP_ENV=preview
# Vuota: il sito genera la propria chiave sul server (storage/framework/app.key).
APP_KEY=${APP_KEY}
APP_DEBUG=false
APP_URL='${APP_URL}'
APP_TIMEZONE=UTC
APP_LOCALE=it
APP_FALLBACK_LOCALE=it

EDISON_PREVIEW=true
PREVIEW_PASSWORD='${PREVIEW_PASSWORD}'
# Niente riga di comando sul hosting: al primo accesso dopo ogni pubblicazione il
# sito aggiorna da solo il database (migrazioni, permessi, account demo).
EDISON_AUTO_MIGRATE=true
EDISON_DEPLOY_ID=${DEPLOY_ID}
# HTTPS terminato da un proxy davanti al sito.
TRUSTED_PROXIES=*

DB_CONNECTION=mysql
DB_HOST='${DB_HOST}'
DB_PORT=3306
DB_DATABASE='${DB_DATABASE}'
DB_USERNAME='${DB_USERNAME}'
DB_PASSWORD='${DB_PASSWORD}'

SESSION_DRIVER=database
SESSION_ENCRYPT=true
SESSION_SECURE_COOKIE=true
SESSION_SAME_SITE=lax
CACHE_STORE=database
QUEUE_CONNECTION=sync
FILESYSTEM_DISK=local

LOG_CHANNEL=single
LOG_LEVEL=warning

# Argon2id con i parametri minimi OWASP (m=19 MiB, t=2): l'hosting gratuito ha CPU e memoria limitate.
ARGON_MEMORY=19456
ARGON_TIME=2
ARGON_THREADS=1

# Le email non partono: finiscono in storage/logs/laravel.log.
MAIL_MAILER=log
MAIL_FROM_ADDRESS=anteprima@example.test
MAIL_FROM_NAME=Edison
ENV

# No config/route/view cache: they would contain the absolute paths of this machine.
rm -f bootstrap/cache/config.php bootstrap/cache/routes-*.php bootstrap/cache/events.php
find storage/logs storage/framework/views storage/framework/sessions storage/framework/cache \
  -type f ! -name .gitignore -delete

echo "==> Protezioni (.htaccess)"
cp "${HERE}/root.htaccess" .htaccess
for dir in app bootstrap config database lang resources routes storage vendor; do
  cp "${HERE}/deny.htaccess" "${dir}/.htaccess"
done

find . -type d -exec chmod 755 {} +
find . -type f -exec chmod 644 {} +

if [ "${SKIP_ZIP:-0}" != "1" ] && command -v zip > /dev/null; then
  rm -f "${OUTPUT_DIR}.zip"
  zip -qr "${OUTPUT_DIR}.zip" .
  echo "==> Pacchetto: ${OUTPUT_DIR} e ${OUTPUT_DIR}.zip (deploy ${DEPLOY_ID})"
else
  echo "==> Pacchetto: ${OUTPUT_DIR} (deploy ${DEPLOY_ID})"
fi
