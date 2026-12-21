<#
.SYNOPSIS
    Runs one load-test tier against a disposable MySQL container and a local server.

.DESCRIPTION
    1. Starts MySQL 8.0 in Docker on port 3307 (separate from any local MySQL).
    2. Recreates the database from the migrations (V5 seed data is skipped).
    3. Prepares the OSRM route grid once, then stops OSRM during the measurement.
    4. Builds and starts the Spring server, runs citizen.py + operator.py through
       run_tier.py, then stops the server.
    5. Writes results under load-tests/results/<tier>/<timestamp>/.

.EXAMPLE
    .\load-tests\run_tier.ps1 -Tier baseline
.EXAMPLE
    .\load-tests\run_tier.ps1 -Tier baseline -IndexMode drop   # before/after index comparison
.EXAMPLE
    .\load-tests\run_tier.ps1 -Tier stress
#>
param(
    [ValidateSet('baseline', 'stress', 'spike')]
    [string]$Tier = 'baseline',
    [ValidateSet('keep', 'drop')]
    [string]$IndexMode = 'keep',
    [int]$ServerPort = 8080,
    [switch]$SkipOsrmStop
)

$ErrorActionPreference = 'Continue'  # native tools write warnings to stderr; exit codes are checked below
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $root

# ---------------------------------------------------------------- 1. MySQL
$env:DB_PORT = '3307'
docker compose up -d mysql 2>$null | Out-Null
Write-Host 'Waiting for MySQL on port 3307...'
$ready = $false
for ($attempt = 0; $attempt -lt 60; $attempt++) {
    $health = docker inspect --format '{{.State.Health.Status}}' dispatch-mysql 2>$null
    if ($health -eq 'healthy') { $ready = $true; break }
    Start-Sleep -Seconds 2
}
if (-not $ready) { throw 'MySQL did not become ready. Is Docker Desktop running?' }

# ---------------------------------------------------------------- 2. Schema
docker exec -e MYSQL_PWD=root dispatch-mysql mysql -uroot -e "CREATE DATABASE IF NOT EXISTS dispatch;" | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Cannot connect to MySQL as root (password root).' }

$migrations = @(
    'V1__schema.sql',
    'V2__seed_priority_config.sql',
    'V3__procedures.sql',
    'V4__triggers.sql',
    'V6__make_current_locations_lat_lng_nullable.sql',
    'V7__drop_operators_last_seen_at.sql',
    'V8__integrity_constraints_and_triggers.sql',
    'V9__operator_lifecycle_schema_edit.sql',
    'V10__operator_lifecycle_procedures.sql',
    'V11__register_operator.sql',
    'V12__admin_dashboard.sql',
    'V13__routing_config.sql'
)
Write-Host 'Applying migrations (V5 seed is skipped)...'
foreach ($migration in $migrations) {
    Get-Content -Raw "server/src/main/resources/db/migration/$migration" -ErrorAction Stop |
        docker exec -e MYSQL_PWD=root -i dispatch-mysql mysql -uroot dispatch
    if ($LASTEXITCODE -ne 0) { throw "Migration $migration failed." }
}
if ($IndexMode -eq 'drop') {
    docker exec -e MYSQL_PWD=root dispatch-mysql mysql -uroot dispatch -e "ALTER TABLE incidents DROP INDEX idx_incidents_status;" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not drop idx_incidents_status.' }
    Write-Host 'Dropped idx_incidents_status for the before/after comparison.'
}

# ------------------------------------------------------- 3. Python + routes
$python = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'
if (-not (Test-Path $python)) {
    Write-Host 'Creating the Python environment...'
    python -m venv (Join-Path $PSScriptRoot '.venv')
    & $python -m pip install --quiet -r (Join-Path $PSScriptRoot 'requirements.txt')
}
if (-not (Test-Path (Join-Path $PSScriptRoot 'routing_cache\grid_8.json'))) {
    Write-Host 'Preparing the street-route grid with OSRM (once)...'
    & $python (Join-Path $PSScriptRoot 'prepare_routes.py')
    if ($LASTEXITCODE -ne 0) { throw 'prepare_routes.py failed. Is OSRM running?' }
}
if (-not $SkipOsrmStop) {
    docker compose stop osrm 2>$null | Out-Null
    Write-Host 'OSRM stopped for the measurement.'
}

# ---------------------------------------------------------------- 4. Server
$listener = Get-NetTCPConnection -LocalPort $ServerPort -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($listener) {
    $owner = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
    if ($owner.CommandLine -like '*dispatch-0.0.1-SNAPSHOT.jar*') {
        Write-Host "Stopping a leftover dispatch server on port $ServerPort (PID $($owner.ProcessId))..."
        Stop-Process -Id $owner.ProcessId -Force
        Start-Sleep -Seconds 2
    }
    if (Get-NetTCPConnection -LocalPort $ServerPort -State Listen -ErrorAction SilentlyContinue) {
        throw "Port $ServerPort is already in use. Stop the other server or pass -ServerPort <free port>."
    }
}
if (-not (Test-Path 'C:\Program Files\Java\jdk-25')) {
    throw 'Java 25 not found at C:\Program Files\Java\jdk-25.'
}
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-25'

Write-Host 'Building the server...'
Push-Location server
mvn -q "-Dmaven.test.skip=true" package
$buildCode = $LASTEXITCODE
Pop-Location
if ($buildCode -ne 0) { throw 'Server build failed.' }

$jar = Get-ChildItem server\target\*.jar |
    Where-Object { $_.Name -notmatch 'original' } |
    Select-Object -First 1
$env:DB_URL = 'jdbc:mysql://localhost:3307/dispatch?serverTimezone=UTC&allowPublicKeyRetrieval=true&useSSL=false'
$env:DB_USER = 'dispatch'
$env:DB_PASSWORD = 'dispatch'

$logDir = Join-Path $PSScriptRoot 'results'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$serverLog = Join-Path $logDir 'server.log'
$serverErr = Join-Path $logDir 'server.err.log'
Write-Host 'Starting the server...'
$server = $null
$java = Join-Path $env:JAVA_HOME 'bin\java.exe'
$server = Start-Process $java -ArgumentList @('-jar', "`"$($jar.FullName)`"", "--server.port=$ServerPort") `
    -RedirectStandardOutput $serverLog -RedirectStandardError $serverErr `
    -PassThru -NoNewWindow

try {
    $up = $false
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        $code = curl.exe -s -o NUL -w '%{http_code}' "http://localhost:$ServerPort/api/auth/me"
        if ($code -ne '000') { $up = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $up) { throw "The server did not start; see $serverLog" }

    # ------------------------------------------------------------ 5. Load test
    & $python (Join-Path $PSScriptRoot 'run_tier.py') --tier $Tier --index-mode $IndexMode --server-url "http://localhost:$ServerPort"
    $code = $LASTEXITCODE
}
finally {
    if ($server) {
        Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue
    }
    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        if (-not (Get-NetTCPConnection -LocalPort $ServerPort -State Listen -ErrorAction SilentlyContinue)) { break }
        Start-Sleep -Milliseconds 500
    }
}

exit $code
