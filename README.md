## How to run

You need **Java 17+** and **MySQL 8.0 or newer**. Get MySQL in either of the two ways below, whichever is easier for you. They give the same result.

### Step 1: Start the database (pick ONE)

#### Option A: Docker (if you have Docker Desktop)
Open Docker Desktop, then run this in the project root:
```bash
docker compose up -d      # start MySQL (first time takes a minute)
docker compose ps         # wait until it says "healthy"
```
Useful later:
```bash
docker compose stop       # stop it (data is kept)
docker compose start      # start it again
docker compose down -v    # delete everything and start clean (then run "up -d" again)
```

> **Do you also have MySQL / Workbench installed on your computer?**
> Then port 3306 is probably taken and Docker will fail with *"ports are not available"*.
> Run Docker's MySQL on port 3307 instead:
> 1. Create a file named `.env` in the project root containing exactly one line (no quotes, no spaces):
>    ```
>    DB_PORT=3307
>    ```
>    
> 2. Run `docker compose down` and then `docker compose up -d`.
> 3. Tell the server to use port 3307 (see "Using different settings" below).
>
> Or skip Docker and use Option B with your installed MySQL.

#### Option B: MySQL installed on your computer (Workbench)
Open Workbench (or any MySQL client), connect as `root`, and run:
```sql
CREATE DATABASE dispatch;
CREATE USER 'dispatch'@'%' IDENTIFIED BY 'dispatch';
GRANT ALL PRIVILEGES ON dispatch.* TO 'dispatch'@'%';
```
You only do this once. To start clean later: `DROP DATABASE dispatch;` and run the first line again.

### Step 2: Run the server
Open the project in IntelliJ and run `DispatchApplication`
(or, from the `server` folder: `mvn spring-boot:run`).


### Using different settings? (only if the defaults don't fit)
The defaults are database `dispatch`, user `dispatch`, password `dispatch`, port `3306`.
If yours are different (for example Docker on port 3307, or another password):
1. In `server/src/main/resources/`, copy `application-local.properties.example`
   to `application-local.properties` and fill in your values. For Docker on 3307, the URL becomes:
   ```
   spring.datasource.url=jdbc:mysql://localhost:3307/dispatch?serverTimezone=UTC&allowPublicKeyRetrieval=true&useSSL=false
   ```
2. In IntelliJ: Run > Edit Configurations > `DispatchApplication` > **Active profiles**: `local`

Both files (`.env` and `application-local.properties`) are git-ignored, so your settings stay on your machine.

### Common problems
| Problem | Fix |
|---|---|
| `Access denied for user` | Wrong username or password. Check Step 1 (Option B) or your local file |
| `Communications link failure` / connection refused | MySQL isn't running, or the port is different from 3306 |
| Docker: *"ports are not available"* / port 3306 in use | You also have MySQL installed. Use `DB_PORT=3307` in `.env` (see the note under Option A), or use Option B |
| Docker fails with *"failed to read .env"* | The `.env` file must contain only `DB_PORT=3307`, with no quotes or extra text |
| Server connects but you see the wrong data | It is connected to your installed MySQL (3306), not Docker (3307). Check the port in `application-local.properties` and that the `local` profile is active |
| Your local settings are ignored | The `local` profile isn't active in IntelliJ |