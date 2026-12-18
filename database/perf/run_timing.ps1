<#
.SYNOPSIS
    Builds the perf database from scratch and times the hot queries with and without their indexes.

.DESCRIPTION
    1. Drops and recreates the perf database (default dispatch_perf, never your dev database).
    2. Loads every migration in server/src/main/resources/db/migration in version order.
    3. Runs volume_generator.sql (100k operators, ~51k incidents).
    4. Loads timing.sql (the timing procedures).
    5. For each round, times every hot query with the indexes and without them,
       alternating which goes first, and keeps the median per query.
    6. Captures EXPLAIN ANALYZE for each query with and without its index.
    7. Prints the table and writes everything to the group's report.

    -Group chooses what to measure:
      dispatch (default)  the Phase 1 queries and indexes         -> results.md, over 10 minutes
      feed                the admin dashboard and the V12 indexes -> feed_results.md, about a minute

    Defaults match docker-compose.yml (root/root on 127.0.0.1:3306).

.EXAMPLE
    .\database\perf\run_timing.ps1
.EXAMPLE
    .\database\perf\run_timing.ps1 -Group feed
.EXAMPLE
    .\database\perf\run_timing.ps1 -User me -Password secret -Port 3307 -Rounds 5
#>
param(
    [string]$MySql    = "mysql",
    [string]$HostName = "127.0.0.1",
    [int]   $Port     = 3306,
    [string]$User     = "root",
    [string]$Password = "root",
    [string]$Database = "dispatch_perf",
    [int]   $Rounds   = 3,
    [ValidateSet("dispatch", "feed")]
    [string]$Group    = "dispatch",
    [switch]$Docker
)

$ErrorActionPreference = "Stop"

if ($Database -eq "dispatch") {
    throw "Refusing to use 'dispatch': this script drops and rebuilds the database. Use a separate name."
}

$perfDir      = $PSScriptRoot
$repoRoot     = (Resolve-Path (Join-Path $perfDir "..\..")).Path
$migrationDir = Join-Path $repoRoot "server\src\main\resources\db\migration"
$resultsFile  = Join-Path $perfDir $(if ($Group -eq "feed") { "feed_results.md" } else { "results.md" })

# --- Locate mysql or Docker Compose mysql ------------------------------------
$useDocker = [bool]$Docker
$mysqlBin = $null
if (-not $useDocker) {
    $cmd = Get-Command $MySql -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $mysqlBin = $cmd.Source }
    elseif (Test-Path "C:\Program Files\MySQL") {
        $mysqlBin = Get-ChildItem -Path "C:\Program Files\MySQL" -Filter "mysql.exe" -Recurse -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $mysqlBin) {
        if (Get-Command docker -ErrorAction SilentlyContinue) { $useDocker = $true }
        else { throw "mysql client not found. Pass its path with -MySql or run with Docker." }
    }
}

$dockerExe = $null
if ($useDocker) {
    $dockerExe = (Get-Command docker -ErrorAction Stop | Select-Object -First 1).Source
    $running = & $dockerExe compose --project-directory $repoRoot ps --status running --services mysql 2>$null
    if ($LASTEXITCODE -ne 0 -or -not ($running -contains "mysql")) {
        throw "Docker Compose 'mysql' service is not running. Start it with 'docker compose up -d mysql' first."
    }
    if (-not $PSBoundParameters.ContainsKey("Password")) {
        $cfgJson = (& $dockerExe compose --project-directory $repoRoot config --format json 2>$null) -join "`n"
        if ($cfgJson) {
            $cfg = $cfgJson | ConvertFrom-Json
            if ($cfg.services.mysql.environment.MYSQL_ROOT_PASSWORD) {
                $Password = [string]$cfg.services.mysql.environment.MYSQL_ROOT_PASSWORD
            }
        }
    }
}

function Invoke-Sql {
    param([string]$Sql, [switch]$NoDatabase, [switch]$Table, [switch]$Stdin)
    $mysqlArgs = @("--user=$User", "--default-character-set=utf8mb4")
    if (-not $useDocker) { $mysqlArgs = @("--host=$HostName", "--port=$Port") + $mysqlArgs }
    if (-not $NoDatabase) { $mysqlArgs += "--database=$Database" }
    if ($Table) { $mysqlArgs += "--table" } else { $mysqlArgs += @("-N", "-B") }
    if (-not $Stdin) { $mysqlArgs += @("-e", $Sql) }

    if ($useDocker) {
        $dockerArgs = @("compose", "--project-directory", $repoRoot, "exec", "-T", "-e", "MYSQL_PWD=$Password", "mysql", "mysql") + $mysqlArgs
        $out = if ($Stdin) { $Sql | & $dockerExe @dockerArgs } else { & $dockerExe @dockerArgs }
    }
    else {
        $env:MYSQL_PWD = $Password
        $out = if ($Stdin) { $Sql | & $mysqlBin @mysqlArgs } else { & $mysqlBin @mysqlArgs }
    }
    if ($LASTEXITCODE -ne 0) {
        throw "mysql failed ($LASTEXITCODE) on: $($Sql.Substring(0, [Math]::Min(120, $Sql.Length)))"
    }
    return $out
}

function Invoke-SqlFile {
    param([string]$Path)
    $sql = Get-Content -Raw -LiteralPath $Path
    if ($Path -match 'V1__schema\.sql$') {
        $sql = [regex]::Replace($sql, '(?im)^\s*(DROP\s+DATABASE|CREATE\s+DATABASE|USE\s+dispatch)[^\r\n]*\r?\n?', '')
    }
    Invoke-Sql $sql -Stdin | Out-Null
}

function Get-Median {
    param([double[]]$Values)
    $sorted = $Values | Sort-Object
    $mid = [Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) { return $sorted[$mid] }
    return ($sorted[$mid - 1] + $sorted[$mid]) / 2
}

# Our own indexes: dropped for "without" and added back with the same definition as V1 and V12.
$ownIndexes = @(
    @{ Table = "current_locations"; Name = "idx_current_locations_box"; Columns = "latitude, longitude, recorded_at"; Group = "dispatch" },
    @{ Table = "incidents";         Name = "idx_incidents_status";      Columns = "status"; Group = "dispatch" },
    @{ Table = "incidents";         Name = "idx_incidents_created_at";  Columns = "created_at"; Group = "feed" },
    @{ Table = "incidents";         Name = "idx_incidents_assigned_at"; Columns = "assigned_at"; Group = "feed" },
    @{ Table = "incidents";         Name = "idx_incidents_arrived_at";  Columns = "arrived_at"; Group = "feed" },
    @{ Table = "incidents";         Name = "idx_incidents_resolved_at"; Columns = "resolved_at"; Group = "feed" }
) | Where-Object { $_.Group -eq $Group }

function Remove-OwnIndexes {
    foreach ($ix in $ownIndexes) { Invoke-Sql "ALTER TABLE $($ix.Table) DROP INDEX $($ix.Name)" | Out-Null }
}
function Add-OwnIndexes {
    foreach ($ix in $ownIndexes) { Invoke-Sql "ALTER TABLE $($ix.Table) ADD INDEX $($ix.Name) ($($ix.Columns))" | Out-Null }
    Invoke-Sql "ANALYZE TABLE current_locations, incidents" | Out-Null
}

# Each entry: label, which index it depends on, CALL text for with/without.
$queries = @(
    @{ Key = "candidates"; Label = "find_candidate_operators (nearest 5)";     Index = "idx_current_locations_box";
       With = "CALL perf_time_candidates(@ms, @n)";           Without = "CALL perf_time_candidates(@ms, @n)" },
    @{ Key = "pending";    Label = "Pending incident pick (assign_next_incident)"; Index = "idx_incidents_status";
       With = "CALL perf_time_pending_pick(@ms, @n)";         Without = "CALL perf_time_pending_pick(@ms, @n)" },
    @{ Key = "mine";       Label = "My incidents (by reporter)";              Index = "fk_incidents_reporter";
       With = "CALL perf_time_my_incidents(TRUE, @ms, @n)";   Without = "CALL perf_time_my_incidents(FALSE, @ms, @n)" },
    @{ Key = "duty";       Label = "Active duty session (by operator)";       Index = "uq_duty_sessions_one_open";
       With = "CALL perf_time_active_duty(TRUE, @ms, @n)";    Without = "CALL perf_time_active_duty(FALSE, @ms, @n)" },
    @{ Key = "updates";    Label = "Location update (write cost)";            Index = "idx_current_locations_box"; Write = $true;
       With = "CALL perf_time_location_updates(@ms, @n)";     Without = "CALL perf_time_location_updates(@ms, @n)" },
    @{ Key = "feedFirst";  Label = "Event feed, newest page";                 Index = "idx_incidents_*_at"; Group = "feed";
       With = "CALL perf_time_feed_first(@ms, @n)";           Without = "CALL perf_time_feed_first(@ms, @n)" },
    @{ Key = "feedOlder";  Label = "Event feed, older page";                  Index = "idx_incidents_*_at"; Group = "feed";
       With = "CALL perf_time_feed_older(@ms, @n)";           Without = "CALL perf_time_feed_older(@ms, @n)" },
    @{ Key = "response";   Label = "Response time, last 24 hours";            Index = "idx_incidents_arrived_at"; Group = "feed";
       With = "CALL perf_time_response_time(@ms, @n)";        Without = "CALL perf_time_response_time(@ms, @n)" },
    @{ Key = "lifecycle";  Label = "One incident from report to resolve (write cost)"; Index = "idx_incidents_*_at"; Group = "feed"; Write = $true;
       With = "CALL perf_time_lifecycle(@ms, @n)";            Without = "CALL perf_time_lifecycle(@ms, @n)" }
) | Where-Object { $(if ($_.Group) { $_.Group } else { "dispatch" }) -eq $Group }

function Measure-All {
    param([string]$Config)
    foreach ($q in $queries) {
        $call = if ($Config -eq "with") { $q.With } else { $q.Without }
        $line = Invoke-Sql "$call; SELECT @ms, @n;"
        $parts = ($line | Select-Object -Last 1) -split "`t"
        $script:samples += [pscustomobject]@{
            Key = $q.Key; Config = $Config; Ms = [double]$parts[0]; Calls = [int]$parts[1]
        }
    }
}

$sw = [Diagnostics.Stopwatch]::StartNew()

# --- 1-4. Build ----------------------------------------------------------------
Write-Host "Recreating database $Database on ${HostName}:$Port ..."
Invoke-Sql "DROP DATABASE IF EXISTS $Database; CREATE DATABASE $Database;" -NoDatabase | Out-Null

$migrations = Get-ChildItem $migrationDir -Filter "V*__*.sql" |
    Sort-Object { [int]($_.Name -replace '^V(\d+)__.*$', '$1') }
foreach ($m in $migrations) {
    Write-Host "  migration $($m.Name)"
    Invoke-SqlFile $m.FullName
}

Write-Host "Generating volume data (about 20-40 s) ..."
Invoke-SqlFile (Join-Path $perfDir "volume_generator.sql")
Write-Host "Loading timing procedures ..."
Invoke-SqlFile (Join-Path $perfDir "timing.sql")

foreach ($ix in $ownIndexes) {
    $exists = Invoke-Sql "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = '$($ix.Table)' AND index_name = '$($ix.Name)'"
    if ([int]$exists -eq 0) { throw "Index $($ix.Name) is missing from $($ix.Table). Are the migrations up to date?" }
}

# --- 5. Measure ---------------------------------------------------------------
$script:samples = @()
Write-Host "Warm-up pass ..."
Measure-All "with"
$script:samples = @()

for ($r = 1; $r -le $Rounds; $r++) {
    # Alternate the order so background noise doesn't always hit the same side.
    $order = if ($r % 2 -eq 1) { @("with", "without") } else { @("without", "with") }
    foreach ($config in $order) {
        Write-Host "Round $r of ${Rounds}: $config indexes ..."
        if ($config -eq "without") { Remove-OwnIndexes }
        Measure-All $config
        if ($config -eq "without") { Add-OwnIndexes }
    }
}

# --- 6. EXPLAIN ANALYZE -------------------------------------------------------
$explainSetup = @"
SELECT latitude, longitude INTO @lat, @lng FROM incidents WHERE status = 'pending' ORDER BY id LIMIT 1;
SET @dlat = 1000 / 111320;
SET @dlng = @dlat / COS(RADIANS(@lat));
SET @cutoff = NOW(3) - INTERVAL 86400 SECOND;
SELECT CAST(config_value AS DECIMAL(10, 4)) INTO @aging FROM system_config WHERE config_key = 'aging_rate_per_min';
SELECT MIN(id) INTO @reporter FROM users WHERE email LIKE 'perf\_citizen\_%@perf.local';
SELECT MIN(id) INTO @operator FROM users WHERE email LIKE 'perf\_op\_%@perf.local';
"@
$explains = [ordered]@{
    "find_candidate_operators: cursor query, 1 km box around the first pending incident" = @{
        Sql = @"
EXPLAIN ANALYZE
SELECT cl.operator_id, ST_Distance_Sphere(POINT(cl.longitude, cl.latitude), POINT(@lng, @lat)) AS dist
FROM current_locations cl STRAIGHT_JOIN operators o ON o.user_id = cl.operator_id
WHERE cl.latitude BETWEEN @lat - @dlat AND @lat + @dlat
  AND cl.longitude BETWEEN @lng - @dlng AND @lng + @dlng
  AND cl.recorded_at >= @cutoff AND o.status = 'available'
HAVING dist <= 1000 ORDER BY dist, cl.operator_id LIMIT 5
"@; Hint = $null }
    "Pending incident pick" = @{
        Sql = @"
EXPLAIN ANALYZE
SELECT i.id, i.latitude, i.longitude FROM incidents i JOIN severity_weights sw ON i.severity = sw.severity
WHERE i.status = 'pending'
ORDER BY (sw.weight + (TIMESTAMPDIFF(MICROSECOND, i.created_at, NOW(3)) / 60000000.0) * @aging) DESC, i.created_at, i.id
LIMIT 1
"@; Hint = $null }
    "My incidents (first generated citizen)" = @{
        Sql = "EXPLAIN ANALYZE SELECT * FROM incidents {HINT} WHERE reporter_id = @reporter ORDER BY created_at DESC, id DESC"
        Hint = "IGNORE INDEX (fk_incidents_reporter)" }
    "Active duty session (first generated operator)" = @{
        Sql = "EXPLAIN ANALYZE SELECT * FROM duty_sessions {HINT} WHERE operator_id = @operator AND ended_at IS NULL ORDER BY started_at DESC LIMIT 1"
        Hint = "IGNORE INDEX (uq_duty_sessions_one_open)" }
}
if ($Group -eq "feed") {
    $explains = [ordered]@{
        "Event feed, newest page" = @{
            Sql = @"
EXPLAIN ANALYZE
SELECT e.type_rank, e.event_at, i.id, i.severity, i.status, i.latitude, i.longitude, o.callsign
FROM (SELECT * FROM (
      (SELECT id AS incident_id, created_at AS event_at, 0 AS type_rank FROM incidents
       WHERE created_at IS NOT NULL ORDER BY created_at DESC, id DESC LIMIT 51)
      UNION ALL
      (SELECT id AS incident_id, assigned_at AS event_at, 1 AS type_rank FROM incidents
       WHERE assigned_at IS NOT NULL ORDER BY assigned_at DESC, id DESC LIMIT 51)
      UNION ALL
      (SELECT id AS incident_id, arrived_at AS event_at, 2 AS type_rank FROM incidents
       WHERE arrived_at IS NOT NULL ORDER BY arrived_at DESC, id DESC LIMIT 51)
      UNION ALL
      (SELECT id AS incident_id, resolved_at AS event_at, 3 AS type_rank FROM incidents
       WHERE resolved_at IS NOT NULL ORDER BY resolved_at DESC, id DESC LIMIT 51)) AS merged
      ORDER BY event_at DESC, incident_id DESC, type_rank DESC LIMIT 51) AS e
JOIN incidents i ON i.id = e.incident_id
LEFT JOIN operators o ON o.user_id = i.operator_id
ORDER BY e.event_at DESC, e.incident_id DESC, e.type_rank DESC
"@; Hint = $null }
        "Event feed, page from 15 days ago" = @{
            Sql = @"
EXPLAIN ANALYZE
SELECT e.type_rank, e.event_at, i.id, i.severity, i.status, i.latitude, i.longitude, o.callsign
FROM (SELECT * FROM (
      (SELECT id AS incident_id, created_at AS event_at, 0 AS type_rank FROM incidents
       WHERE created_at <= (NOW(3) - INTERVAL 15 DAY) AND (created_at < (NOW(3) - INTERVAL 15 DAY) OR id < 0) ORDER BY created_at DESC, id DESC LIMIT 51)
      UNION ALL
      (SELECT id AS incident_id, assigned_at AS event_at, 1 AS type_rank FROM incidents
       WHERE assigned_at <= (NOW(3) - INTERVAL 15 DAY) AND (assigned_at < (NOW(3) - INTERVAL 15 DAY) OR id < 0) ORDER BY assigned_at DESC, id DESC LIMIT 51)
      UNION ALL
      (SELECT id AS incident_id, arrived_at AS event_at, 2 AS type_rank FROM incidents
       WHERE arrived_at <= (NOW(3) - INTERVAL 15 DAY) AND (arrived_at < (NOW(3) - INTERVAL 15 DAY) OR id < 0) ORDER BY arrived_at DESC, id DESC LIMIT 51)
      UNION ALL
      (SELECT id AS incident_id, resolved_at AS event_at, 3 AS type_rank FROM incidents
       WHERE resolved_at <= (NOW(3) - INTERVAL 15 DAY) AND (resolved_at < (NOW(3) - INTERVAL 15 DAY) OR id < 0) ORDER BY resolved_at DESC, id DESC LIMIT 51)) AS merged
      ORDER BY event_at DESC, incident_id DESC, type_rank DESC LIMIT 51) AS e
JOIN incidents i ON i.id = e.incident_id
LEFT JOIN operators o ON o.user_id = i.operator_id
ORDER BY e.event_at DESC, e.incident_id DESC, e.type_rank DESC
"@; Hint = $null }
        "Response time, last 24 hours" = @{
            Sql = "EXPLAIN ANALYZE SELECT AVG(response_seconds), MIN(response_seconds), MAX(response_seconds), COUNT(*) FROM v_response_times WHERE arrived_at >= NOW(3) - INTERVAL 24 HOUR AND arrived_at < NOW(3)"
            Hint = $null }
    }
}

function Get-Explains {
    param([string]$Config)
    $result = [ordered]@{}
    foreach ($name in $explains.Keys) {
        $e = $explains[$name]
        $hint = if ($Config -eq "without" -and $e.Hint) { $e.Hint } else { "" }
        $sql = $e.Sql -replace '\{HINT\}', $hint
        $raw = Invoke-Sql "$explainSetup`n$sql;"
        $result[$name] = (($raw | Select-Object -Last 1) -replace '\\n', "`n").TrimEnd()
    }
    return $result
}

Write-Host "Capturing EXPLAIN ANALYZE ..."
$explainWith = Get-Explains "with"
Remove-OwnIndexes
$explainWithout = Get-Explains "without"
Add-OwnIndexes

# --- 7. Report -----------------------------------------------------------------
$rows = @()
foreach ($q in $queries) {
    $w  = @($samples | Where-Object { $_.Key -eq $q.Key -and $_.Config -eq "with" })
    $wo = @($samples | Where-Object { $_.Key -eq $q.Key -and $_.Config -eq "without" })
    $calls = $w[0].Calls
    $withMs    = Get-Median ($w  | ForEach-Object { $_.Ms / $_.Calls })
    $withoutMs = Get-Median ($wo | ForEach-Object { $_.Ms / $_.Calls })
    $rows += [pscustomobject]@{
        Query          = $q.Label
        Index          = $q.Index
        Calls          = $calls
        "With (ms)"    = [Math]::Round($withMs, 3)
        "Without (ms)" = [Math]::Round($withoutMs, 3)
        "Ratio"        = $(if ($q.Write) { "{0:N2}x cost" -f ($withMs / $withoutMs) }
                           else { "{0:N1}x faster" -f ($withoutMs / $withMs) })
    }
}

$version   = Invoke-Sql "SELECT VERSION()"
$counts    = Invoke-Sql "SELECT 'users', COUNT(*) FROM users UNION ALL SELECT 'operators', COUNT(*) FROM operators UNION ALL SELECT 'current_locations', COUNT(*) FROM current_locations UNION ALL SELECT 'incidents', COUNT(*) FROM incidents UNION ALL SELECT 'pending incidents', COUNT(*) FROM incidents WHERE status = 'pending' UNION ALL SELECT 'duty_sessions', COUNT(*) FROM duty_sessions"
$cpu       = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
$ramGb     = [Math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$commit    = (& git -C $repoRoot rev-parse --short HEAD 2>$null)
$dirty     = if (& git -C $repoRoot status --porcelain 2>$null) { " (with uncommitted changes)" } else { "" }

$md = New-Object System.Text.StringBuilder
[void]$md.AppendLine("# Hot-query timings")
[void]$md.AppendLine("")
[void]$md.AppendLine("Generated by ``database/perf/run_timing.ps1 -Group $Group``. Don't edit by hand: rerun the script.")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Setting | Value |")
[void]$md.AppendLine("|---|---|")
[void]$md.AppendLine("| Date | $(Get-Date -Format 'yyyy-MM-dd HH:mm') |")
[void]$md.AppendLine("| Commit | $commit$dirty |")
[void]$md.AppendLine("| MySQL | $version |")
[void]$md.AppendLine("| Machine | $cpu, $ramGb GB RAM |")
[void]$md.AppendLine("| Rounds | $Rounds (median reported; with/without order alternates each round) |")
[void]$md.AppendLine("")
[void]$md.AppendLine("## Data")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Table | Rows |")
[void]$md.AppendLine("|---|---|")
foreach ($c in $counts) { $p = $c -split "`t"; [void]$md.AppendLine("| $($p[0]) | $($p[1]) |") }
[void]$md.AppendLine("")
[void]$md.AppendLine("## Results (ms per call, median)")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Query | Index | Calls per run | With index | Without index | Effect |")
[void]$md.AppendLine("|---|---|---|---|---|---|")
foreach ($row in $rows) {
    [void]$md.AppendLine("| $($row.Query) | ``$($row.Index)`` | $($row.Calls) | $($row.'With (ms)') | $($row.'Without (ms)') | $($row.Ratio) |")
}
[void]$md.AppendLine("")
[void]$md.AppendLine("## All samples (ms per call)")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Query | Config | Round values |")
[void]$md.AppendLine("|---|---|---|")
foreach ($q in $queries) {
    foreach ($config in @("with", "without")) {
        $vals = ($samples | Where-Object { $_.Key -eq $q.Key -and $_.Config -eq $config } |
                 ForEach-Object { "{0:N3}" -f ($_.Ms / $_.Calls) }) -join ", "
        [void]$md.AppendLine("| $($q.Label) | $config | $vals |")
    }
}
[void]$md.AppendLine("")
[void]$md.AppendLine("## EXPLAIN ANALYZE")
foreach ($name in $explainWith.Keys) {
    [void]$md.AppendLine("")
    [void]$md.AppendLine("### $name")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("With index:")
    [void]$md.AppendLine("")
    [void]$md.AppendLine('```')
    [void]$md.AppendLine($explainWith[$name])
    [void]$md.AppendLine('```')
    [void]$md.AppendLine("")
    [void]$md.AppendLine("Without index:")
    [void]$md.AppendLine("")
    [void]$md.AppendLine('```')
    [void]$md.AppendLine($explainWithout[$name])
    [void]$md.AppendLine('```')
}

[IO.File]::WriteAllText($resultsFile, $md.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$sw.Stop()
Write-Host ""
$rows | Format-Table -AutoSize | Out-String | Write-Host
Write-Host ("Done in {0:N0} s. Full report: {1}" -f $sw.Elapsed.TotalSeconds, $resultsFile)
