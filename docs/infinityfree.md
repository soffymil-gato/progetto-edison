# Anteprima su InfinityFree (gratuita, sempre online, con database)

InfinityFree è un hosting PHP gratuito: niente carta di credito, sito sempre acceso, database MySQL incluso. Serve a mostrare la piattaforma **senza il database aziendale di Edison**:

- database **MySQL proprio**, con **dati dimostrativi**. I dati inseriti dal gestionale **restano** anche dopo ogni aggiornamento del sito;
- etichetta «Anteprima — dati dimostrativi» in ogni pagina;
- **nessuna indicizzazione** (`robots.txt` `Disallow: /` e `X-Robots-Tag: noindex`);
- email non inviate: finiscono nel log.

Staging e produzione usano SQL Server e l'infrastruttura di Edison: vedi [`deployment.md`](deployment.md). L'anteprima su Render è descritta in [`preview.md`](preview.md).

## Come funziona

InfinityFree non offre riga di comando: niente Composer né `php artisan`. Per questo:

1. GitHub Actions prepara il pacchetto con `deploy/infinityfree/build.sh`: dipendenze PHP, asset compilati e file `.env` dell'anteprima.
2. Lo verifica su Apache + MariaDB.
3. Lo carica via FTP cifrato nella cartella `htdocs/` con `deploy/infinityfree/ftp-sync.sh`:
   - trasferisce **solo i file cambiati** dall'ultima pubblicazione. Li riconosce dall'elenco delle impronte (SHA-256) che lascia sul server, in `storage/deploy-manifest.txt`;
   - lavora **a lotti** di 300 file, con 4 connessioni insieme. Se la connessione cade si ricollega e rimanda il lotto interrotto;
   - aggiorna l'elenco sul server dopo ogni lotto: se una pubblicazione si ferma del tutto, la successiva carica solo quello che manca;
   - carica il `.env` **per ultimo**. Contiene l'identificativo della pubblicazione, quindi il database si aggiorna solo quando tutto il codice nuovo è sul server;
   - elimina i file tolti dal progetto, ma mai quelli scritti dal sito (`storage/`, `bootstrap/cache/`: chiave, log, sessioni).
4. **Alla prima visita dopo ogni pubblicazione** il sito aggiorna da solo il database: migrazioni, permessi e account demo. Se ne occupa `App\Support\DeployMigrator`. Nel frattempo le altre richieste ricevono per qualche secondo la pagina «Servizio in manutenzione».
5. La **chiave applicativa** viene generata dal sito sul server la prima volta e conservata in `storage/framework/app.key`: non passa da GitHub e resta uguale a ogni pubblicazione.

Il file `.htaccess` principale gira ogni richiesta a `public/` e forza HTTPS. Le cartelle applicative negano l'accesso diretto. Il risultato: `.env`, sorgenti, log e chiave non sono raggiungibili dal web.

> Il repository è pubblico. Il pacchetto contiene password e configurazione, per questo **non viene mai salvato come artifact**: va direttamente a InfinityFree. Le credenziali restano nei segreti di GitHub.

## Prima configurazione (una volta sola)

### Su InfinityFree

1. Registrati su infinityfree.com, poi crea un **hosting account** gratuito. Scegli un **sottodominio gratuito**, ad esempio `edisonanteprima.infinityfreeapp.com`. Usa l'indirizzo **senza** `www.`: il `www` non ha HTTPS.
2. Nella pagina dell'account annota:
   - il **nome utente** (ha la forma `if0_12345678`);
   - la **password dell'hosting account**. È quella dell'FTP e del database, non quella con cui entri sul sito di InfinityFree.
3. Dal **pannello di controllo** apri **MySQL Databases** e crea un database, ad esempio `edison`. Annota:
   - il **nome completo** (es. `if0_12345678_edison`);
   - il **MySQL hostname** (es. `sql123.infinityfree.com`).
4. Imposta **PHP 8.3 o superiore**, se il pannello lo permette (voce sulla versione PHP). Laravel 13 non parte con versioni precedenti.
5. Non serve caricare niente: il file di benvenuto in `htdocs` può restare, non verrà più mostrato.

### Su GitHub

Apri il repository, poi **Settings → Secrets and variables → Actions**.

**Secrets** (scheda *Secrets*, pulsante *New repository secret*):

| Nome | Valore |
|---|---|
| `INFINITYFREE_PASSWORD` | Password dell'hosting account (FTP e database) |
| `PREVIEW_PASSWORD` | Password degli account demo, almeno 12 caratteri, senza apostrofo. Condividila solo con chi deve provare l'anteprima |

**Variables** (scheda *Variables*, pulsante *New repository variable*):

| Nome | Valore | Esempio |
|---|---|---|
| `INFINITYFREE_FTP_USER` | Nome utente dell'hosting account. **Finché manca, il workflow non fa nulla** | `if0_12345678` |
| `INFINITYFREE_URL` | Indirizzo del sito, con `https://` | `https://edisonanteprima.infinityfreeapp.com` |
| `INFINITYFREE_DB_HOST` | MySQL hostname | `sql123.infinityfree.com` |
| `INFINITYFREE_DB_NAME` | Nome completo del database | `if0_12345678_edison` |

Facoltative:

| Nome | Tipo | Quando serve |
|---|---|---|
| `INFINITYFREE_BRANCH` | variabile | Branch da pubblicare a ogni push. Se assente: il branch principale del repository |
| `INFINITYFREE_DB_USER` | variabile | Solo se l'utente MySQL è diverso dal nome utente dell'hosting account |
| `INFINITYFREE_DB_PASSWORD` | segreto | Solo se la password MySQL è diversa da quella dell'hosting account |
| `INFINITYFREE_FTP_PROTOCOL` | variabile | `ftps` (predefinito, connessione cifrata). Usa `ftp` solo se la connessione cifrata non funziona: la password viaggerebbe in chiaro |
| `INFINITYFREE_FTP_PARALLEL` | variabile | Connessioni FTP usate insieme, predefinito `4`. Abbassala a `2` se il server rifiuta le connessioni («too many connections») |
| `APP_KEY` | segreto | Di solito non serve: il sito genera la propria chiave |

## Pubblicazione

- **Automatica:** a ogni push sul branch indicato in `INFINITYFREE_BRANCH`, o sul branch principale se la variabile non c'è.
- **Manuale:** *Actions → Anteprima su InfinityFree → Run workflow*. GitHub mostra il pulsante solo quando il workflow è presente nel branch principale.

Il **primo caricamento è lento**, anche decine di minuti: sono migliaia di file. I successivi caricano solo i file cambiati. Se una pubblicazione fallisce a metà, rilanciala: riprende da dove si era fermata.

Durante il caricamento il sito può dare errori, per esempio 403 o 500, finché i file non sono tutti al loro posto.

**Dopo la prima pubblicazione:**

1. Apri l'indirizzo del sito. Alla prima visita il sito prepara il database: può comparire per qualche secondo «Servizio in manutenzione». In quel caso ricarica la pagina.
2. Prova l'accesso al gestionale con un account demo.
3. Apri `https://<indirizzo>/.env`: deve comparire «Pagina non trovata».

## Account dimostrativi

Usano tutti la password `PREVIEW_PASSWORD`. Vengono creati alla prima visita; quelli esistenti non vengono più modificati.

| Area | Indirizzo | Credenziale |
|---|---|---|
| Gestionale (Super Admin) | `/gestionale` | `anteprima.admin@example.test` |
| Gestionale (Operatore, senza permessi aggiuntivi) | `/gestionale` | `anteprima.operatore@example.test` |
| Area clienti | `/area-clienti` | nome utente `cliente.demo` (oppure `anteprima.cliente@example.test`) |

## Dati

- I dati stanno nel database MySQL di InfinityFree. Le pubblicazioni **non** li cancellano: aggiornano solo la struttura delle tabelle.
- Per una copia di sicurezza: pannello di controllo → **phpMyAdmin** → *Esporta*.
- Per ripartire da zero: svuota il database da phpMyAdmin, poi pubblica di nuovo. Gli account demo vengono ricreati alla prima visita.

## Limiti

- I limiti del piano gratuito, secondo le recensioni del 2026: circa 50.000 visite al giorno, CPU e memoria contenute, niente cron. Bastano per mostrare il progetto.
- **Controllo del browser:** alla prima visita InfinityFree può mostrare un breve controllo automatico, ed è normale. Per lo stesso motivo il sito risponde solo ai browser: strumenti automatici e API esterne non lo raggiungono.
- Le email (inviti, recupero password) non partono: sono scritte in `storage/logs/laravel.log`, leggibile via FTP.
- Niente worker delle code: le operazioni vengono eseguite subito, nella richiesta stessa.
- Password con parametri Argon2id ridotti al minimo OWASP (m=19 MiB, t=2), per stare nei limiti di CPU e memoria.
- `TRUSTED_PROXIES=*` serve a riconoscere l'HTTPS del proxy davanti al sito. È accettabile solo per un'anteprima.

## Caricamento manuale (senza GitHub Actions)

Serve un computer con PHP 8.3 (estensioni `pdo_mysql` e `mbstring`), Composer 2 e Node.js 22.

1. Crea il pacchetto dalla radice del repository:

   ```bash
   APP_URL='https://edisonanteprima.infinityfreeapp.com' PREVIEW_PASSWORD='scegli-una-password' DB_HOST='sql123.infinityfree.com' DB_DATABASE='if0_12345678_edison' DB_USERNAME='if0_12345678' DB_PASSWORD='password-hosting' deploy/infinityfree/build.sh
   ```

   Il risultato è nella cartella `build/infinityfree`, più l'archivio `build/infinityfree.zip`. Contengono password: non vanno committati né condivisi.

2. Collegati con un client FTP, ad esempio FileZilla:
   - **host:** `ftpupload.net`;
   - **utente:** il nome utente `if0_...`;
   - **password:** quella dell'hosting account;
   - **porta:** 21;
   - **cifratura:** *Richiedi FTP esplicito su TLS*.

3. Carica il **contenuto** di `build/infinityfree`, compresi i file che iniziano con il punto (`.env`, `.htaccess`), dentro **`htdocs`**.

## Verifica in locale e in CI

La CI (job «Pacchetto InfinityFree») costruisce il pacchetto a ogni push, poi lo serve con `php:8.3-apache` e MariaDB. Controlla:

- prima visita con creazione del database;
- pagine e asset;
- accesso demo al gestionale e all'area clienti;
- redirect a HTTPS;
- che `.env`, sorgenti, log e chiave **non** siano raggiungibili;
- che dopo una seconda pubblicazione simulata dati e chiave restino.

Poi prova il caricamento con `deploy/infinityfree/ci-ftp-sync.sh` su un server `pure-ftpd` locale che, come `ftpupload.net`, accetta solo connessioni cifrate. Controlla:

- che dopo il primo caricamento il server contenga esattamente il pacchetto;
- che la seconda volta vadano solo i file cambiati e vengano eliminati quelli tolti, conservando chiave, log e cache del sito;
- che se la connessione cade a metà il caricamento riprenda;
- che una pubblicazione fermata del tutto venga completata dalla successiva senza ricaricare tutto.

Con Docker si può lanciare lo stesso controllo in locale:

```bash
PREVIEW_PASSWORD='...' deploy/infinityfree/ci-smoke.sh build/infinityfree
```

## Problemi frequenti

| Sintomo | Causa probabile |
|---|---|
| Il workflow non parte (job *skipped*) | Manca la variabile `INFINITYFREE_FTP_USER`, oppure il push non è sul branch indicato |
| Il workflow fallisce subito con «Configurazione mancante» | Manca uno dei segreti o delle variabili elencati nel messaggio |
| Il passo FTP fallisce con un errore di connessione o di TLS | Riprova più tardi: `ftpupload.net` a volte non risponde, e la nuova pubblicazione riprende da dove si era fermata. Con «too many connections» imposta `INFINITYFREE_FTP_PARALLEL` a `2`. Se l'errore è di TLS, imposta `INFINITYFREE_FTP_PROTOCOL` a `ftp` |
| Errore 403 sulla home | Il caricamento non è ancora finito (manca `public/index.php`): attendi la fine della pubblicazione o rilanciala |
| Pagina bianca o errore 500 con «Composer detected issues in your platform» | Versione PHP inferiore a 8.3 |
| «Servizio in manutenzione» che non sparisce | Il database non è raggiungibile. Controlla `INFINITYFREE_DB_HOST`, `INFINITYFREE_DB_NAME` e la password. Il dettaglio è in `storage/logs/laravel.log`, via FTP |
| L'accesso torna sempre alla pagina di login, oppure compare «La pagina era scaduta» | Il sito è aperto senza HTTPS, per esempio con `www.` davanti |
| Errore sull'algoritmo Argon2id | Il PHP dell'hosting non supporta Argon2id: segnalalo, serve un'altra versione PHP |
