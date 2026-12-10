#!/usr/bin/env bash
# Smoke test of the InfinityFree package served by Apache with the package root as
# document root, as in htdocs/ on InfinityFree (the root .htaccess routes
# everything to public/).
#
# Usage: PREVIEW_PASSWORD='...' deploy/infinityfree/smoke-test.sh http://localhost:8080
#
# Requests carry "X-Forwarded-Proto: https", as the hosting's HTTPS proxy does.

# "check && ok || ko" is intended: ok/ko only print and count.
# shellcheck disable=SC2015
set -euo pipefail

BASE="${1:?Indirizzo del sito da verificare, es. http://localhost:8080}"
BASE="${BASE%/}"
: "${PREVIEW_PASSWORD:?PREVIEW_PASSWORD mancante}"
HOST="${BASE#*://}"

failures=0
ok() { echo "ok   $*"; }
ko() { echo "FAIL $*"; failures=$((failures + 1)); }
get() { curl -sS -H 'X-Forwarded-Proto: https' "$@"; }

# Pages and assets.
home="$(get -f "${BASE}/")" && ok "home page" || ko "home page"
grep -q 'Anteprima' <<< "${home}" && ok "etichetta anteprima" || ko "etichetta anteprima assente"
asset="$(grep -oE '/build/assets/[A-Za-z0-9._-]+\.js' <<< "${home}" | head -1 || true)"
if [ -n "${asset}" ] && [ "$(get -o /dev/null -w '%{http_code}' "${BASE}${asset}")" = "200" ]; then
  ok "asset compilati (${asset})"
else
  ko "asset compilati non raggiungibili (${asset:-nessun riferimento})"
fi
grep -q "https://${HOST}/" <<< "${home}" && ok "URL generati in https" || ko "URL generati non in https"
get -f "${BASE}/up" > /dev/null && ok "/up" || ko "/up"
grep -q 'Disallow: /' <<< "$(get -f "${BASE}/robots.txt")" && ok "robots.txt non indicizzabile" || ko "robots.txt"
get -f "${BASE}/gestionale/login" > /dev/null && ok "login gestionale" || ko "login gestionale"
get -f "${BASE}/area-clienti/login" > /dev/null && ok "login area clienti" || ko "login area clienti"

# Demo login (CSRF: same-origin fetch metadata, as sent by browsers).
login() {
  get -o /dev/null -w '%{http_code} %{redirect_url}' -X POST "${BASE}$1" -H 'Sec-Fetch-Site: same-origin' \
    --data-urlencode "identifier=$2" --data-urlencode "password=${PREVIEW_PASSWORD}"
}
status="$(login /gestionale/login anteprima.admin@example.test)"
[ "${status}" = "302 https://${HOST}/gestionale" ] && ok "accesso demo gestionale" || ko "accesso demo gestionale: ${status}"
status="$(login /area-clienti/login cliente.demo)"
[ "${status}" = "302 https://${HOST}/area-clienti" ] && ok "accesso demo area clienti" || ko "accesso demo area clienti: ${status}"

# Plain HTTP is redirected to HTTPS.
status="$(curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' "${BASE}/gestionale/login")"
[ "${status}" = "301 https://${HOST}/gestionale/login" ] && ok "redirect a https" || ko "redirect a https: ${status}"

# Nothing outside public/ is reachable.
for path in /.env /.htaccess /database/seeders/PreviewSeeder.php /storage/logs/laravel.log /storage/framework/deployed-id /storage/framework/app.key /vendor/autoload.php \
  /composer.json /composer.lock /artisan /bootstrap/app.php /config/app.php /app/Providers/AppServiceProvider.php \
  /public/../.env /%2e%2e/.env /.ftp-deploy-sync-state.json; do
  body="$(get --path-as-is -o - -w '\n%{http_code}' "${BASE}${path}" || true)"
  code="$(tail -n1 <<< "${body}")"
  if { [ "${code}" = "404" ] || [ "${code}" = "403" ] || [ "${code}" = "400" ]; } \
    && ! grep -qE 'APP_KEY|SQLite format|vendor/composer|<\?php' <<< "${body}"; then
    ok "protetto ${path} (${code})"
  else
    ko "ESPOSTO ${path} (${code})"
  fi
done

if [ "${failures}" -gt 0 ]; then
  echo "${failures} controlli falliti." >&2
  exit 1
fi
echo "Tutti i controlli superati."
