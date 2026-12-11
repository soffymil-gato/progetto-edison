#!/usr/bin/env bash
# Uploads the package built by build.sh into htdocs/ on InfinityFree, over FTPS.
#
# Why not a plain "upload everything": the first upload is thousands of files, and
# ftpupload.net is slow per file and may drop the connection. This script:
#   - uploads only what changed since the last deploy: it compares the package with
#     the manifest (one SHA-256 per file) left on the server by the previous deploy;
#   - uploads in batches over a few parallel connections (lftp mirror), reconnects by
#     itself and sends a failed batch again (up to FTP_ATTEMPTS times): an interrupted
#     upload resumes from its last batch instead of starting over;
#   - uploads .env LAST: it carries the new EDISON_DEPLOY_ID, so the site applies
#     migrations only once all the new code is on the server;
#   - checks at the end that every file of the package is on the server with the
#     right size, and uploads again what is missing or different;
#   - deletes the files removed from the package, never what the site writes by
#     itself (storage/, bootstrap/cache/: key, logs, sessions, deploy marker);
#   - records each uploaded batch in the server's manifest: if a deploy stops for
#     good, the next one uploads only what is still missing.
#
# Usage: FTP_USER='if0_...' FTP_PASSWORD='...' deploy/infinityfree/ftp-sync.sh build/infinityfree
# Optional: FTP_HOST (ftpupload.net), FTP_PORT (21), FTP_PROTOCOL (ftps | ftp, default
# ftps: explicit TLS), FTP_REMOTE_DIR (htdocs), FTP_PARALLEL (4), FTP_BATCH (300),
# FTP_ATTEMPTS (6), FTP_CA_FILE (extra CA certificate, for tests with a local server).
# The password is handed to lftp through the environment, never on its command line.
set -euo pipefail
# sort and comm must agree on the order.
export LC_ALL=C

PACKAGE="${1:?Cartella del pacchetto, es. build/infinityfree}"
: "${FTP_USER:?FTP_USER mancante}"
: "${FTP_PASSWORD:?FTP_PASSWORD mancante}"
FTP_HOST="${FTP_HOST:-ftpupload.net}"
FTP_PORT="${FTP_PORT:-21}"
FTP_PROTOCOL="${FTP_PROTOCOL:-ftps}"
FTP_REMOTE_DIR="${FTP_REMOTE_DIR:-htdocs}"
FTP_PARALLEL="${FTP_PARALLEL:-4}"
FTP_BATCH="${FTP_BATCH:-300}"
FTP_ATTEMPTS="${FTP_ATTEMPTS:-6}"
FTP_CA_FILE="${FTP_CA_FILE:-}"
MANIFEST=storage/deploy-manifest.txt

# These values end up inside lftp scripts: allow only plain characters.
SAFE='^[A-Za-z0-9._@+/-]+$'
for name in FTP_USER FTP_HOST FTP_REMOTE_DIR; do
  if ! [[ "${!name}" =~ ${SAFE} ]]; then
    echo "${name} contiene caratteri non ammessi." >&2
    exit 1
  fi
done
for name in FTP_PORT FTP_PARALLEL FTP_BATCH FTP_ATTEMPTS; do
  if ! [[ "${!name}" =~ ^[1-9][0-9]*$ ]]; then
    echo "${name} deve essere un numero." >&2
    exit 1
  fi
done
case "${FTP_PROTOCOL}" in
  ftps) ;;
  ftp) echo "::warning::FTP senza cifratura: la password viaggia in chiaro." ;;
  *) echo "FTP_PROTOCOL deve essere ftps o ftp." >&2; exit 1 ;;
esac
if [ -n "${FTP_CA_FILE}" ] && ! [[ "${FTP_CA_FILE}" =~ ${SAFE} ]]; then
  echo "FTP_CA_FILE contiene caratteri non ammessi." >&2
  exit 1
fi
if [ ! -f "${PACKAGE}/.env" ] || [ ! -f "${PACKAGE}/public/index.php" ]; then
  echo "${PACKAGE} non sembra un pacchetto di build.sh (manca .env o public/index.php)." >&2
  exit 1
fi
command -v lftp > /dev/null || { echo "lftp non installato." >&2; exit 1; }

PACKAGE="$(cd "${PACKAGE}" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

export LFTP_PASSWORD="${FTP_PASSWORD}"
SETTINGS="${WORK}/settings.lftp"
{
  echo "set cmd:fail-exit yes"
  echo "set net:timeout 30"
  echo "set net:max-retries 5"
  echo "set net:reconnect-interval-base 5"
  echo "set net:reconnect-interval-max 60"
  echo "set ftp:passive-mode yes"
  echo "set ftp:list-options -a"
  echo "set xfer:clobber yes"
  echo "set mirror:set-permissions no"
  if [ "${FTP_PROTOCOL}" = ftps ]; then
    echo "set ftp:ssl-allow yes"
    echo "set ftp:ssl-force yes"
    echo "set ftp:ssl-protect-data yes"
    echo "set ftp:ssl-protect-list yes"
    echo "set ssl:verify-certificate yes"
  else
    echo "set ftp:ssl-allow no"
  fi
  [ -z "${FTP_CA_FILE}" ] || echo "set ssl:ca-file ${FTP_CA_FILE}"
  echo "open --env-password -u ${FTP_USER} -p ${FTP_PORT} ftp://${FTP_HOST}"
} > "${SETTINGS}"

# Runs an lftp script (after the settings and the login), retrying the whole script
# if it fails: every script here can be repeated safely.
run_lftp() {
  local script="$1" label="$2" attempt
  for attempt in $(seq 1 "${FTP_ATTEMPTS}"); do
    if lftp -f <(cat "${SETTINGS}" "${script}"); then
      return 0
    fi
    echo "::warning::${label}: tentativo ${attempt}/${FTP_ATTEMPTS} non riuscito."
    [ "${attempt}" -lt "${FTP_ATTEMPTS}" ] && sleep $((attempt * 15))
  done
  echo "::error::${label}: non riuscito dopo ${FTP_ATTEMPTS} tentativi."
  return 1
}

echo "==> Elenco dei file del pacchetto"
# "<sha256> <path>", sorted by path; .env is uploaded apart (last), the manifest is ours.
(
  cd "${PACKAGE}"
  find . -type f ! -path ./.env ! -path "./${MANIFEST}" -print0 \
    | sort -z | xargs -0 sha256sum | sed -E 's#^([0-9a-f]{64})  \./#\1 #'
) > "${WORK}/local"
bad="$(cut -d' ' -f2- "${WORK}/local" | grep -Ev "${SAFE}" || true)"
if [ -n "${bad}" ]; then
  echo "Nomi di file non ammessi nel pacchetto:" >&2
  echo "${bad}" >&2
  exit 1
fi
echo "    $(wc -l < "${WORK}/local") file"

echo "==> Manifest dell'ultimo deploy sul server"
printf 'get %s/%s -o %s/remote-raw\n' "${FTP_REMOTE_DIR}" "${MANIFEST}" "${WORK}" > "${WORK}/get.lftp"
# A missing manifest (first deploy) is not an error: everything is uploaded. It is
# asked for three times, so that a dropped connection does not cause a full upload.
# Only well-formed lines are trusted.
got=no
for attempt in 1 2 3; do
  if lftp -f <(cat "${SETTINGS}" "${WORK}/get.lftp") > /dev/null 2>&1; then got=yes; break; fi
  [ "${attempt}" -lt 3 ] && sleep 5
done
if [ "${got}" = yes ]; then
  grep -E '^[0-9a-f]{64} [A-Za-z0-9._@+/-]+$' "${WORK}/remote-raw" | sort -k2 > "${WORK}/remote" || true
  echo "    trovato: $(wc -l < "${WORK}/remote") file"
else
  : > "${WORK}/remote"
  echo "    nessuno: si caricano tutti i file"
fi

# Changed or new: lines of the package not in the old manifest. Removed: paths only
# in the old manifest, except what the site itself writes or owns.
comm -23 <(sort "${WORK}/local") <(sort "${WORK}/remote") | cut -d' ' -f2- > "${WORK}/changed"
comm -13 <(cut -d' ' -f2- "${WORK}/local" | sort) <(cut -d' ' -f2- "${WORK}/remote" | sort) \
  | grep -Ev '^(storage/|bootstrap/cache/|\.env$)' > "${WORK}/removed" || true
echo "    da caricare: $(wc -l < "${WORK}/changed"), da eliminare: $(wc -l < "${WORK}/removed")"

# Uploads ${WORK}/manifest.txt as the server's manifest. Its folder may not exist yet
# (first batches of a first deploy): create it, an "already exists" is fine.
put_manifest() {
  {
    echo "set cmd:fail-exit no"
    printf 'mkdir -f -p %s/%s\n' "${FTP_REMOTE_DIR}" "$(dirname "${MANIFEST}")"
    echo "set cmd:fail-exit yes"
    printf 'put %s/manifest.txt -o %s/%s\n' "${WORK}" "${FTP_REMOTE_DIR}" "${MANIFEST}"
  } > "${WORK}/manifest.lftp"
  run_lftp "${WORK}/manifest.lftp" "Caricamento del manifest"
}

if [ -s "${WORK}/changed" ]; then
  # Batches of FTP_BATCH files: a batch that fails (after lftp's own reconnections) is
  # sent again whole, so the result never depends on the server's clock or listings.
  # After each batch the server's manifest records it: if this run stops for good,
  # the next one uploads only what is still missing.
  cp "${WORK}/remote" "${WORK}/progress"
  split -l "${FTP_BATCH}" -d -a 4 "${WORK}/changed" "${WORK}/batch-"
  batches=("${WORK}"/batch-*)
  echo "==> Caricamento dei file nuovi o modificati: ${#batches[@]} lotti, ${FTP_PARALLEL} connessioni"
  n=0
  for batch in "${batches[@]}"; do
    n=$((n + 1))
    rm -rf "${WORK}/stage"
    mkdir -p "${WORK}/stage"
    (cd "${PACKAGE}" && tr '\n' '\0' < "${batch}" | xargs -0 cp --parents -t "${WORK}/stage")
    # --transfer-all: upload every file of the batch, whatever is already there;
    # --overwrite: replace in place (no delete first: one round trip less per file).
    printf 'mirror -R --transfer-all --overwrite --parallel=%s --no-symlinks %s/stage %s\n' \
      "${FTP_PARALLEL}" "${WORK}" "${FTP_REMOTE_DIR}" > "${WORK}/mirror.lftp"
    run_lftp "${WORK}/mirror.lftp" "Lotto ${n}/${#batches[@]}"
    # Progress: the old manifest with the new hash of every file of this batch.
    awk 'FNR == NR { done[$0] = 1; next } ($2 in done)' "${batch}" "${WORK}/local" > "${WORK}/batch-lines"
    awk 'FNR == NR { done[$2] = 1; next } !($2 in done)' "${WORK}/batch-lines" "${WORK}/progress" \
      | cat - "${WORK}/batch-lines" | sort -k2 > "${WORK}/manifest.txt"
    cp "${WORK}/manifest.txt" "${WORK}/progress"
    put_manifest
    echo "    lotto ${n}/${#batches[@]}: $(wc -l < "${batch}") file ($(date -u +%H:%M:%S))"
  done
fi

if [ -s "${WORK}/removed" ]; then
  echo "==> Eliminazione dei file tolti dal pacchetto"
  {
    # A file already gone (e.g. a deploy interrupted after this step) is fine.
    echo "set cmd:fail-exit no"
    sed "s#^#rm -f ${FTP_REMOTE_DIR}/#" "${WORK}/removed"
  } > "${WORK}/rm.lftp"
  run_lftp "${WORK}/rm.lftp" "Eliminazione"
fi

# Final check on the whole package, before .env: every file must be on the server
# with the right size. What is missing or different (lost by the server, deleted by
# hand, an interrupted transfer) is uploaded again. Files that exist only on the
# server are left alone.
echo "==> Verifica: ogni file del pacchetto sul server, con la dimensione giusta"
printf 'mirror -R --ignore-time --no-symlinks --parallel=%s --exclude-glob .env --verbose=1 %s %s\n' \
  "${FTP_PARALLEL}" "${PACKAGE}" "${FTP_REMOTE_DIR}" > "${WORK}/verify.lftp"
verified=yes
run_lftp "${WORK}/verify.lftp" "Verifica" > "${WORK}/verify.log" || verified=no
grep -v '^Making directory' "${WORK}/verify.log" || true
[ "${verified}" = yes ] || exit 1
fixed="$(grep -c '^Transferring file' "${WORK}/verify.log" || true)"
echo "    file mancanti o diversi ricaricati: ${fixed}"

echo "==> .env (per ultimo: avvia l'aggiornamento del database alla prima visita)"
printf 'put %s/.env -o %s/.env\n' "${PACKAGE}" "${FTP_REMOTE_DIR}" > "${WORK}/env.lftp"
run_lftp "${WORK}/env.lftp" "Caricamento di .env"

echo "==> Manifest del deploy"
cp "${WORK}/local" "${WORK}/manifest.txt"
put_manifest

echo "==> Fatto: $(wc -l < "${WORK}/changed") file caricati, $(wc -l < "${WORK}/removed") eliminati."
