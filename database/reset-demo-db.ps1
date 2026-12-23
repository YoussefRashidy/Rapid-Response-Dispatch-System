<#
.SYNOPSIS
    Resets the demo database and reseeds it without sample incidents.

.DESCRIPTION
    Starts the dispatch-mysql container, drops and recreates the dispatch
    database from the migrations, and applies the account, operator, location
    and duty-session parts of V5__seed.sql. The incident section of V5 is
    intentionally omitted so the admin dashboard starts empty.

    V5 marks the first two seeded operators as busy because they have sample
    incidents. Because those incidents are omitted here, those operators are
    changed to available after seeding.

.EXAMPLE
    .\database\reset-demo-db.ps1
#>

$ErrorActionPreference = 'Continue' # Native commands are checked explicitly below.

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$migrationDirectory = Join-Path $root 'server\src\main\resources\db\migration'

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker was not found on PATH. Start Docker Desktop and run this script again.'
}

function Invoke-MySqlText {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Sql,

        [string]$Database
    )

    $dockerArgs = @('exec', '-e', 'MYSQL_PWD=root', '-i', 'dispatch-mysql', 'mysql', '-uroot')
    if ($Database) {
        $dockerArgs += $Database
    }

    $Sql | & docker @dockerArgs
    if ($LASTEXITCODE -ne 0) {
        throw 'MySQL command failed. See the output above.'
    }
}

function Invoke-MySqlFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [string]$Database
    )

    $sql = Get-Content -Raw -LiteralPath $Path -ErrorAction Stop
    Invoke-MySqlText -Sql $sql -Database $Database
}

# Start MySQL on the host port used by the demo checklist.
$env:DB_PORT = '3307'
docker compose --project-directory $root up -d mysql 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw 'Could not start the dispatch-mysql container. Is Docker Desktop running?'
}

Write-Host 'Waiting for MySQL...'
$ready = $false
for ($attempt = 0; $attempt -lt 60; $attempt++) {
    $health = docker inspect --format '{{.State.Health.Status}}' dispatch-mysql 2>$null
    if ($health -eq 'healthy') {
        $ready = $true
        break
    }
    Start-Sleep -Seconds 2
}
if (-not $ready) {
    throw 'MySQL did not become healthy. Check: docker compose ps'
}

# V1 drops and recreates dispatch, so it must run without a database argument.
Invoke-MySqlFile -Path (Join-Path $migrationDirectory 'V1__schema.sql')

$beforeSeed = @(
    'V2__seed_priority_config.sql',
    'V3__procedures.sql',
    'V4__triggers.sql'
)
foreach ($migration in $beforeSeed) {
    Invoke-MySqlFile -Path (Join-Path $migrationDirectory $migration) -Database 'dispatch'
}

# Apply only the account/operator/location/duty-session part of V5. Stop at
# its incident section so the demo dashboard does not start with sample data.
$seedPath = Join-Path $migrationDirectory 'V5__seed.sql'
$seedSql = Get-Content -Raw -LiteralPath $seedPath -ErrorAction Stop
$incidentMarker = $seedSql.IndexOf('-- 9. Incidents', [StringComparison]::Ordinal)
if ($incidentMarker -lt 0) {
    throw "Could not find the incident section marker in $seedPath; refusing to guess which seed rows to omit."
}
$seedWithoutIncidents = $seedSql.Substring(0, $incidentMarker)
$seedWithoutIncidents += @"

-- V5 marks the first two operators busy for its sample incidents. Those
-- incidents are omitted here, so leave both operators available instead.
UPDATE operators
SET status = 'available'
WHERE status = 'busy';
"@
Invoke-MySqlText -Sql $seedWithoutIncidents -Database 'dispatch'

$afterSeed = @(
    'V6__make_current_locations_lat_lng_nullable.sql',
    'V7__drop_operators_last_seen_at.sql',
    'V8__integrity_constraints_and_triggers.sql',
    'V9__operator_lifecycle_schema_edit.sql',
    'V10__operator_lifecycle_procedures.sql',
    'V11__register_operator.sql',
    'V12__admin_dashboard.sql',
    'V13__routing_config.sql'
)
foreach ($migration in $afterSeed) {
    Invoke-MySqlFile -Path (Join-Path $migrationDirectory $migration) -Database 'dispatch'
}

$verificationSql = 'SELECT (SELECT COUNT(*) FROM incidents), (SELECT COUNT(*) FROM users), (SELECT COUNT(*) FROM operators WHERE status = ''busy'');'
$verification = docker exec -e MYSQL_PWD=root dispatch-mysql mysql -uroot dispatch -N -B -e $verificationSql
if ($LASTEXITCODE -ne 0) {
    throw 'The reset completed, but verification against MySQL failed.'
}
$counts = ($verification | Select-Object -First 1) -split "`t"
if ($counts.Count -ne 3 -or [int]$counts[0] -ne 0 -or [int]$counts[2] -ne 0) {
    throw "Reset verification failed: incidents=$($counts[0]), users=$($counts[1]), busy operators=$($counts[2])."
}

Write-Host "Demo database reset complete: $($counts[1]) seeded users, 0 incidents, 0 busy operators."
Write-Host 'Admin login: admin@dispatch.local / password123'
