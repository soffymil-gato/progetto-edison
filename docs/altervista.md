# Anteprima su Altervista

Alternativa gratuita a Render ([`preview.md`](preview.md)) per mostrare la piattaforma **senza il database di Edison**. Come su Render:

- database **SQLite** con **dati dimostrativi** sintetici;
- etichetta «Anteprima — dati dimostrativi» in ogni pagina;
- **nessuna indicizzazione** (`robots.txt` `Disallow: /` e `X-Robots-Tag: noindex`);
- email non inviate: finiscono nel log.

Staging e produzione usano sempre SQL Server: vedi [`deployment.md`](deployment.md).

## Come funziona

Altervista non offre SSH, Composer né `php artisan`. Per questo tutto viene preparato prima, da `deploy/altervista/build.sh`:

- dipendenze PHP senza quelle di sviluppo;
- asset compilati con Vite;
- file `.env` dell'anteprima, con chiave applicativa generata a ogni pacchetto;
- database `database/preview.sqlite` già migrato, con gli account demo.

Il risultato si carica così com'è nella **radice** del sito Altervista.

Altervista serve la radice del sito, non `public/`. Il file `.htaccess` principale:

- gira ogni richiesta a `public/`;
- forza HTTPS.

Le cartelle applicative hanno inoltre un proprio `.htaccess` che nega l'accesso. Il risultato: `.env`, database, log e `vendor` non sono raggiungibili dal web.

Il workflow GitHub **Anteprima su Altervista** (`.github/workflows/altervista.yml`) fa tutto da solo:

1. costruisce il pacchetto;
2. lo verifica su Apache con gli stessi controlli dello smoke test;
3. lo carica via FTP.

Carica solo i file cambiati rispetto alla pubblicazione precedente. Le credenziali restano nei segreti di GitHub.

> Il repository è pubblico. Il pacchetto contiene la chiave applicativa e gli hash delle password demo, per questo **non viene mai salvato come artifact**: va direttamente ad Altervista.

## Prima configurazione (una volta sola)

### Su Altervista

1. Usa un sito **dedicato e vuoto**, di tipo hosting PHP con accesso FTP (non AlterBlog né WordPress gestito). Il pacchetto prende il controllo dell'intera radice del sito: eventuali file presenti restano sul server ma non vengono più serviti.
2. Imposta **PHP 8.3 o superiore** dal pannello di controllo. Di solito la voce è in *Risorse → Modifica impostazioni PHP*. Laravel 13 non parte con versioni precedenti.
3. Verifica che **HTTPS** sia attivo per il sito. Senza HTTPS gli accessi non funzionano, perché i cookie di sessione sono `Secure`.

### Su GitHub

Apri il repository, poi **Settings → Secrets and variables → Actions**.

**Secrets** (scheda *Secrets*):

| Nome | Valore |
|---|---|
| `ALTERVISTA_FTP_PASSWORD` | Password FTP del sito Altervista, di solito quella dell'account |
| `PREVIEW_PASSWORD` | Password degli account demo, almeno 12 caratteri. Condividila solo con chi deve provare l'anteprima |

**Variables** (scheda *Variables*):

| Nome | Valore |
|---|---|
| `ALTERVISTA_SITE` | Nome del sito, cioè la parte prima di `.altervista.org` (es. `edisonanteprima`). È anche il nome utente FTP. **Obbligatoria**: finché manca il workflow non fa nulla |
| `ALTERVISTA_BRANCH` | Facoltativa. Branch da pubblicare a ogni push. Se assente: il branch principale del repository |
| `ALTERVISTA_FTP_PROTOCOL` | Facoltativa. `ftps` (predefinito, connessione cifrata). Usa `ftp` solo se la connessione cifrata non funziona: la password viaggerebbe in chiaro |

## Pubblicazione

- **Automatica:** a ogni push sul branch indicato in `ALTERVISTA_BRANCH`, o sul branch principale se la variabile non c'è.
- **Manuale:** *Actions → Anteprima su Altervista → Run workflow*. GitHub mostra il pulsante solo quando il workflow è presente nel branch principale.

Il **primo caricamento è lento**, decine di minuti: sono migliaia di file. I successivi caricano solo i file cambiati.

L'indirizzo finale è `https://<ALTERVISTA_SITE>.altervista.org`.

## Account dimostrativi

Usano tutti la password `PREVIEW_PASSWORD`.

| Area | Indirizzo | Credenziale |
|---|---|---|
| Gestionale (Super Admin) | `/gestionale` | `anteprima.admin@example.test` |
| Gestionale (Operatore, senza permessi aggiuntivi) | `/gestionale` | `anteprima.operatore@example.test` |
| Area clienti | `/area-clienti` | nome utente `cliente.demo` (oppure `anteprima.cliente@example.test`) |

## Limiti

- **A ogni pubblicazione i dati demo ripartono da zero**, perché il database viene ricaricato. Si perdono utenti creati, impostazioni compilate e richieste di contatto. Accade lo stesso su Render.
- Le email (inviti, recupero password) non partono: sono scritte in `storage/logs/laravel.log`, leggibile via FTP.
- Non ci sono worker delle code né cron: le operazioni vengono eseguite subito, nella richiesta stessa.
- `TRUSTED_PROXIES=*` serve a riconoscere l'HTTPS del proxy di Altervista. È accettabile solo per un'anteprima.

## Caricamento manuale (senza GitHub Actions)

Serve un computer con PHP 8.3 (estensioni `pdo_sqlite` e `mbstring`), Composer 2 e Node.js 22.

1. Crea il pacchetto dalla radice del repository:

   ```bash
   PREVIEW_PASSWORD='scegli-una-password' APP_URL='https://nomesito.altervista.org' deploy/altervista/build.sh
   ```

   Il risultato è nella cartella `build/altervista`, più l'archivio `build/altervista.zip`. Contengono segreti: non vanno committati né condivisi.

2. Collegati con un client FTP, ad esempio FileZilla:
   - **host:** `nomesito.altervista.org`;
   - **utente:** `nomesito`;
   - **password:** quella dell'account;
   - **porta:** 21;
   - **cifratura:** *Richiedi FTP esplicito su TLS*.

3. Carica il **contenuto** di `build/altervista`, compresi i file che iniziano con il punto (`.env`, `.htaccess`), nella radice del sito.

## Verifica in locale

Lo smoke test controlla:

- pagine pubbliche e asset compilati;
- accesso demo al gestionale e all'area clienti;
- redirect a HTTPS;
- che `.env`, database, log e sorgenti **non** siano raggiungibili.

Si può lanciare contro qualunque Apache che serva il pacchetto con la radice come document root e `AllowOverride All`:

```bash
PREVIEW_PASSWORD='...' deploy/altervista/smoke-test.sh http://localhost:8080
```

Con Docker si può usare lo stesso script della CI:

```bash
PREVIEW_PASSWORD='...' deploy/altervista/ci-smoke.sh build/altervista
```

## Problemi frequenti

| Sintomo | Causa probabile |
|---|---|
| Pagina bianca o errore 500 con «Composer detected issues in your platform» | Versione PHP inferiore a 8.3: cambiala dal pannello |
| L'accesso torna sempre alla pagina di login, oppure compare «La pagina era scaduta» | HTTPS non attivo sul sito |
| Il workflow fallisce nel passo FTP con un errore TLS | Altervista non accetta FTPS per il sito: imposta `ALTERVISTA_FTP_PROTOCOL` a `ftp` |
| «attempt to write a readonly database» | Permessi: la cartella `database/` e il file `preview.sqlite` devono essere scrivibili da PHP |
| Errore sull'algoritmo Argon2id | Il PHP del sito non supporta Argon2id: segnalalo, serve una versione PHP diversa |
