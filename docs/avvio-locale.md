# Avvio in locale su Windows con Docker Desktop

Questa guida avvia la piattaforma sul proprio PC usando la stessa immagine Docker dell'anteprima online ([`preview.md`](preview.md)):

- database **SQLite** interno al container, con **dati dimostrativi** sintetici;
- nessun SQL Server da installare, nessun PHP o Node sul PC;
- email non inviate, ma scritte nel log del container;
- indirizzo: **http://localhost:10000**.

Non sostituisce l'ambiente di sviluppo completo descritto nel [`README`](../README.md), che usa SQL Server.

## Requisiti

- Windows 10 (22H2) o Windows 11, 64 bit, con la virtualizzazione attiva nel BIOS/UEFI.
- [Docker Desktop per Windows](https://docs.docker.com/desktop/setup/install/windows-install/) con il backend WSL 2.
- [Git per Windows](https://git-scm.com/download/win).
- Circa 3 GB liberi su disco per l'immagine.

## 1. Installa Docker Desktop e Git (una volta sola)

1. Scarica e installa Docker Desktop, lasciando selezionata l'opzione **Use WSL 2**.
2. Se l'installazione lo chiede, apri PowerShell come amministratore ed esegui `wsl --install`, poi riavvia il PC.
3. Installa Git per Windows con le opzioni predefinite.
4. Avvia Docker Desktop e attendi che in basso a sinistra compaia **Engine running**.
5. **Chiudi e riapri PowerShell**: una finestra aperta prima dell'installazione non trova i comandi `docker` e `git`.
6. Verifica che rispondano (per `docker` devono comparire sia *Client* sia *Server*):

   ```powershell
   docker version
   git --version
   ```

## 2. Scarica il codice (una volta sola)

```powershell
cd $HOME\Documents
git clone https://github.com/soffymil-gato/progetto-edison.git
cd progetto-edison
```

Per aggiornare il codice in seguito: `git pull`, poi ripeti il passo 3.

## 3. Costruisci l'immagine

Dalla cartella `progetto-edison`:

```powershell
docker build -f docker/preview/Dockerfile -t edison-locale .
```

La prima volta richiede alcuni minuti (scarica PHP, Node e le dipendenze).

## 4. Genera la chiave applicativa (una volta sola)

```powershell
docker run --rm --entrypoint php edison-locale artisan key:generate --show
```

Il comando stampa un valore del tipo `base64:…`. Conservalo: serve a ogni avvio. Non pubblicarlo e non salvarlo nel repository.

## 5. Avvia la piattaforma

Sostituisci i due valori tra virgolette:

- `APP_KEY`: il valore del passo 4;
- `PREVIEW_PASSWORD`: una password a scelta di **almeno 12 caratteri**, usata da tutti gli account demo.

```powershell
docker run -d --name edison -p 10000:10000 `
  -e APP_KEY="base64:INCOLLA-QUI-LA-CHIAVE" `
  -e PREVIEW_PASSWORD="scegli-una-password-lunga" `
  -e APP_URL=http://localhost:10000 `
  edison-locale
```

Dopo qualche secondo apri **http://localhost:10000**. Per controllare che sia pronta:

```powershell
curl.exe -fsS http://localhost:10000/up
```

## Account dimostrativi

Usano tutti la password `PREVIEW_PASSWORD` scelta al passo 5.

| Area | Indirizzo | Credenziale |
|---|---|---|
| Sito pubblico | http://localhost:10000/ | — |
| Gestionale (Super Admin) | http://localhost:10000/gestionale | `anteprima.admin@example.test` |
| Gestionale (Operatore) | http://localhost:10000/gestionale | `anteprima.operatore@example.test` |
| Area clienti | http://localhost:10000/area-clienti | `cliente.demo` |

## Uso quotidiano

| Azione | Comando |
|---|---|
| Fermare | `docker stop edison` |
| Riavviare | `docker start edison` |
| Vedere i log (anche le email) | `docker logs -f edison` |
| Eliminare il container (prima di ricostruire l'immagine) | `docker rm -f edison` |

Per passare a una versione aggiornata del codice: `git pull`, `docker rm -f edison`, poi i passi 3 e 5 (la chiave del passo 4 resta valida).

## Dati

I dati vivono nel container. Restano con `docker stop` / `docker start`, ma **si perdono con `docker rm`**: al nuovo avvio ripartono dai soli account demo.

## Collegare il database aziendale (facoltativo)

Con un backup del database aziendale (es. `PortaleOrdini.bak`) l'area clienti mostra il **catalogo**: articoli e disponibilità, **senza prezzi**. La piattaforma legge il database con un utente in **sola lettura** e non vi scrive mai.

Il backup contiene dati aziendali reali: tienilo fuori dalla cartella `progetto-edison` e non condividerlo.

### 1. SQL Server in Docker (una volta sola)

Scegli una password per l'amministratore `sa` (almeno 12 caratteri con maiuscole, minuscole, cifre e simboli):

```powershell
docker network create edison-net
docker run -d --name edison-sql --network edison-net `
  -e ACCEPT_EULA=Y -e MSSQL_PID=Developer -e MSSQL_SA_PASSWORD="PASSWORD-SA" `
  -p 127.0.0.1:1433:1433 -v edison-sql-data:/var/opt/mssql `
  mcr.microsoft.com/mssql/server:2022-latest
```

Il database è raggiungibile solo da questo PC (`127.0.0.1`) e i dati restano nel volume `edison-sql-data` anche se il container viene eliminato.

Se `edison-sql` esiste già ma è stato creato senza rete, collegalo: `docker network create edison-net`, poi `docker network connect edison-net edison-sql`.

### 2. Ripristina il backup (una volta sola)

```powershell
docker exec edison-sql mkdir -p /var/opt/mssql/backup
docker cp "$HOME\Downloads\PortaleOrdini.bak" edison-sql:/var/opt/mssql/backup/PortaleOrdini.bak
docker exec edison-sql /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P "PASSWORD-SA" -Q "RESTORE DATABASE PortaleOrdini FROM DISK='/var/opt/mssql/backup/PortaleOrdini.bak' WITH MOVE 'PortaleOrdini' TO '/var/opt/mssql/data/PortaleOrdini.mdf', MOVE 'PortaleOrdini_log' TO '/var/opt/mssql/data/PortaleOrdini_log.ldf', RECOVERY"
```

I nomi logici `PortaleOrdini` e `PortaleOrdini_log` sono quelli del backup attuale; per un altro backup leggili con `RESTORE FILELISTONLY`.

### 3. Crea l'utente in sola lettura (una volta sola)

Scegli una seconda password, diversa da quella di `sa`:

```powershell
docker exec edison-sql /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P "PASSWORD-SA" -Q "CREATE LOGIN edison_legacy WITH PASSWORD='PASSWORD-LETTURA'; USE PortaleOrdini; CREATE USER edison_legacy FOR LOGIN edison_legacy; ALTER ROLE db_datareader ADD MEMBER edison_legacy;"
```

### 4. Ricostruisci e avvia la piattaforma con il driver SQL Server

L'immagine va costruita con il driver SQL Server (`WITH_SQLSRV=1`):

```powershell
docker build -f docker/preview/Dockerfile --build-arg WITH_SQLSRV=1 -t edison-locale .
docker rm -f edison
docker run -d --name edison --network edison-net -p 10000:10000 `
  -e APP_KEY="base64:INCOLLA-QUI-LA-CHIAVE" `
  -e PREVIEW_PASSWORD="scegli-una-password-lunga" `
  -e APP_URL=http://localhost:10000 `
  -e LEGACY_DB_HOST=edison-sql `
  -e LEGACY_DB_DATABASE=PortaleOrdini `
  -e LEGACY_DB_USERNAME=edison_legacy `
  -e LEGACY_DB_PASSWORD="PASSWORD-LETTURA" `
  -e LEGACY_DB_TRUST_SERVER_CERTIFICATE=true `
  edison-locale
```

`LEGACY_DB_TRUST_SERVER_CERTIFICATE=true` serve solo in locale: il SQL Server in Docker usa un certificato autofirmato.

Accedi all'area clienti (`cliente.demo`) e apri **Catalogo**. Con `docker stop` / `docker start` i due container ripartono così come sono; avvia prima `edison-sql`.

## Problemi frequenti

| Sintomo | Causa e rimedio |
|---|---|
| `error during connect` / `docker daemon is not running` | Docker Desktop non è avviato: aprilo e attendi **Engine running**. |
| `port is already allocated` | La porta 10000 è occupata. Usa un'altra porta, es. `-p 8080:10000` e `APP_URL=http://localhost:8080`. |
| `Conflict. The container name "/edison" is already in use` | Esiste già un container: `docker start edison`, oppure `docker rm -f edison` e ripeti il passo 5 (con il database aziendale: il passo 4 di «Collegare il database aziendale»). |
| Il container si ferma subito | Guarda `docker logs edison`. Se cita `PREVIEW_PASSWORD`, la password è più corta di 12 caratteri; se cita `APP_KEY`, la chiave manca. |
| Il catalogo dice «momentaneamente non disponibile» | `edison-sql` è fermo o la password di `edison_legacy` è errata: `docker start edison-sql`, poi controlla `docker logs edison`. |
| Il catalogo dice «non ancora collegato» | Il container `edison` è stato avviato senza le variabili `LEGACY_DB_*` del passo 4. |
| Il login rimanda di nuovo alla pagina di accesso | Apri l'indirizzo esatto `http://localhost:10000`, non l'IP del PC: i cookie di sessione sono marcati come sicuri e il browser li accetta senza HTTPS solo su `localhost`. |
