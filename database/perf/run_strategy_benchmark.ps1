<#
.SYNOPSIS
    Compares full scan (A), B-tree box (B) and SPATIAL box (C) for the nearest-operator search.

.DESCRIPTION
    The evidence behind decision log entry 7. For every fleet size and share of available
    operators it:
      1. Rebuilds operators and current_locations and fills them (strategy_benchmark.sql).
      2. Checks that A, B and C return the same operators (checksums must match).
      3. Times A once on the first -FullScanSearches incidents. A reads every operator, so its
         cost does not depend on where the incident is, and it is far slower than B and C.
      4. Times B and C for -Rounds rounds on -Searches incidents, alternating which goes first,
         and keeps the median.
    Then, at the largest fleet size, it times location writes with only the B-tree index,
    only the SPATIAL index and neither, and captures EXPLAIN ANALYZE for B and C.
    Everything goes to database/perf/strategy_results.md.

    It uses its own database (default dispatch_strategy), never your dev database.
    Defaults match docker-compose.yml (root/root on 127.0.0.1:3306).

.EXAMPLE
    .\database\perf\run_strategy_benchmark.ps1
.EXAMPLE
    # Quick run (about a minute): small fleets only.
    .\database\perf\run_strategy_benchmark.ps1 -Sizes 1000,10000
#>
param(
    [string]  $MySql            = "mysql",
    [string]  $HostName         = "127.0.0.1",
    [int]     $Port             = 3306,
    [string]  $User             = "root",
    [string]  $Password         = "root",
    [string]  $Database         = "dispatch_strategy",
    [string[]]$Sizes            = @("1000", "10000", "100000"),
    [string[]]$Availability     = @("0.6", "0.1"),
    [int]     $Searches         = 50,
    [int]     $FullScanSearches = 20,
    [int]     $Rounds           = 3,
    [int]     $Updates          = 10000,
    [switch]  $Docker
)

$ErrorActionPreference = "Stop"

# Accept both -Sizes 1000,10000 and -Sizes "1000,10000" (powershell -File passes the latter).
# New names: the parameters keep their [string[]] type, so the numbers would turn back into text.
$sizeList  = @($Sizes        -join "," -split "," | Where-Object { $_ } | ForEach-Object { [int]$_.Trim() })
$availList = @($Availability -join "," -split "," | Where-Object { $_ } | ForEach-Object {
    [double]::Parse($_.Trim(), [Globalization.CultureInfo]::InvariantCulture) })

if ($Database -eq "dispatch") {
    throw "Refusing to use 'dispatch': this script drops and rebuilds the database. Use a separate name."
}
if ($Searches -gt 200 -or $FullScanSearches -gt $Searches) {
    throw "-Searches must be at most 200 (incidents in strategy_benchmark.sql) and at least -FullScanSearches."
}
if (($sizeList | Measure-Object -Maximum).Maximum -gt 100000) {
    throw "Sizes above 100000 need a bigger bench_seq table in strategy_benchmark.sql."
}

$perfDir     = $PSScriptRoot
$repoRoot    = (Resolve-Path (Join-Path $perfDir "..\..")).Path
$resultsFile = Join-Path $perfDir "strategy_results.md"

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
    param([string]$Sql, [switch]$NoDatabase, [switch]$Stdin)
    $mysqlArgs = @("--user=$User", "--default-character-set=utf8mb4", "-N", "-B")
    if (-not $useDocker) { $mysqlArgs = @("--host=$HostName", "--port=$Port") + $mysqlArgs }
    if (-not $NoDatabase) { $mysqlArgs += "--database=$Database" }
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

function Get-Median {
    param([double[]]$Values)
    $sorted = $Values | Sort-Object
    $mid = [Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) { return $sorted[$mid] }
    return ($sorted[$mid - 1] + $sorted[$mid]) / 2
}

# Same columns as V1 (status values as in the real enum) plus the POINT column option C needs.
$resetTables = @"
DROP TABLE IF EXISTS current_locations;
DROP TABLE IF EXISTS operators;
CREATE TABLE operators (
    user_id BIGINT NOT NULL PRIMARY KEY,
    status  ENUM('off_duty', 'available', 'busy') NOT NULL DEFAULT 'off_duty'
);
CREATE TABLE current_locations (
    operator_id BIGINT       NOT NULL PRIMARY KEY,
    latitude    DECIMAL(9,6) NOT NULL,
    longitude   DECIMAL(9,6) NOT NULL,
    recorded_at DATETIME(3)  NOT NULL,
    pt          POINT        NOT NULL SRID 0
);
"@
$addBtree    = "ALTER TABLE current_locations ADD INDEX idx_box (latitude, longitude, recorded_at)"
$addSpatial  = "ALTER TABLE current_locations ADD SPATIAL INDEX sidx_pt (pt)"
$dropBtree   = "ALTER TABLE current_locations DROP INDEX idx_box"
$dropSpatial = "ALTER TABLE current_locations DROP INDEX sidx_pt"
$analyze     = "ANALYZE TABLE operators, current_locations"

# One CALL in a fresh session; also returns the InnoDB handler reads that session did.
function Invoke-Search {
    param([string]$Variant, [int]$First, [int]$Last)
    $line = Invoke-Sql @"
CALL bench_search('$Variant', $First, $Last, 5, @ms, @boxes, @chk);
SELECT @ms, @boxes, @chk,
       (SELECT SUM(VARIABLE_VALUE) FROM performance_schema.session_status WHERE VARIABLE_NAME LIKE 'Handler_read%');
"@
    $p = ($line | Select-Object -Last 1) -split "`t"
    $n = $Last - $First + 1
    return [pscustomobject]@{
        MsPerSearch    = [double]$p[0] / $n
        Boxes          = [double]$p[1]
        Checksum       = [long]$p[2]
        ReadsPerSearch = [double]$p[3] / $n
    }
}

$sw = [Diagnostics.Stopwatch]::StartNew()

Write-Host "Recreating database $Database on ${HostName}:$Port ..."
Invoke-Sql "DROP DATABASE IF EXISTS $Database; CREATE DATABASE $Database;" -NoDatabase | Out-Null
Invoke-Sql (Get-Content -Raw -LiteralPath (Join-Path $perfDir "strategy_benchmark.sql")) -Stdin | Out-Null

# --- Searches -------------------------------------------------------------------
$searchRows = @()
$samples = @()
foreach ($n in $sizeList) {
    foreach ($avail in $availList) {
        $setup = "{0:N0} operators, {1:P0} available" -f $n, $avail
        Write-Host "Setup: $setup"
        Invoke-Sql $resetTables | Out-Null
        Invoke-Sql "CALL bench_populate($n, $avail)" | Out-Null
        Invoke-Sql "$addBtree; $addSpatial; $analyze" | Out-Null

        # Same answers? (also warms the buffer pool for B and C)
        $checkB = Invoke-Search "B" 1 $FullScanSearches
        $checkC = Invoke-Search "C" 1 $FullScanSearches
        Write-Host "  full scan, $FullScanSearches searches ..."
        $a = Invoke-Search "A" 1 $FullScanSearches
        if ($a.Checksum -ne $checkB.Checksum -or $a.Checksum -ne $checkC.Checksum) {
            throw "Strategies disagree at ${setup}: checksums A=$($a.Checksum) B=$($checkB.Checksum) C=$($checkC.Checksum)"
        }

        $b = @(); $c = @()
        for ($r = 1; $r -le $Rounds; $r++) {
            $order = if ($r % 2 -eq 1) { @("B", "C") } else { @("C", "B") }
            Write-Host "  round $r of ${Rounds}: $($order -join ', ')"
            foreach ($v in $order) {
                $res = Invoke-Search $v 1 $Searches
                if ($v -eq "B") { $b += $res } else { $c += $res }
                $samples += [pscustomobject]@{ Setup = $setup; Variant = $v; Round = $r; Ms = $res.MsPerSearch }
            }
            if ($b[-1].Checksum -ne $c[-1].Checksum) { throw "B and C disagree at $setup, round $r." }
        }

        $searchRows += [pscustomobject]@{
            Operators     = $n
            Available     = "{0:P0}" -f $avail
            "A full scan" = [Math]::Round($a.MsPerSearch, 2)
            "B B-tree"    = [Math]::Round((Get-Median ($b | ForEach-Object { $_.MsPerSearch })), 2)
            "C spatial"   = [Math]::Round((Get-Median ($c | ForEach-Object { $_.MsPerSearch })), 2)
            "Boxes"       = [Math]::Round($b[0].Boxes, 2)
            "Reads A"     = [Math]::Round($a.ReadsPerSearch)
            "Reads B"     = [Math]::Round($b[0].ReadsPerSearch)
            "Reads C"     = [Math]::Round($c[0].ReadsPerSearch)
        }
    }
}

# --- Writes and EXPLAIN at the largest fleet -------------------------------------
$maxN = ($sizeList | Measure-Object -Maximum).Maximum
$writeAvail = $availList[0]
Write-Host ("Writes and EXPLAIN at {0:N0} operators ..." -f $maxN)
Invoke-Sql $resetTables | Out-Null
Invoke-Sql "CALL bench_populate($maxN, $writeAvail)" | Out-Null
Invoke-Sql "$addBtree; $addSpatial; $analyze" | Out-Null

$explainSetup = @"
SELECT latitude, longitude INTO @lat, @lng FROM bench_incidents WHERE id = 1;
SELECT cutoff INTO @cutoff FROM bench_meta;
SET @r = 1000;
SET @dlat = @r / 111320;
SET @dlng = @dlat / COS(RADIANS(@lat));
"@
$explainB = @"
EXPLAIN ANALYZE
SELECT cl.operator_id, ST_Distance_Sphere(POINT(cl.longitude, cl.latitude), POINT(@lng, @lat)) AS dist
FROM current_locations cl FORCE INDEX (idx_box) STRAIGHT_JOIN operators o ON o.user_id = cl.operator_id
WHERE cl.latitude BETWEEN @lat - @dlat AND @lat + @dlat
  AND cl.longitude BETWEEN @lng - @dlng AND @lng + @dlng
  AND cl.recorded_at > @cutoff AND o.status = 'available'
HAVING dist <= @r ORDER BY dist, cl.operator_id LIMIT 5;
"@
$explainC = @"
EXPLAIN ANALYZE
SELECT cl.operator_id, ST_Distance_Sphere(cl.pt, POINT(@lng, @lat)) AS dist
FROM current_locations cl FORCE INDEX (sidx_pt) STRAIGHT_JOIN operators o ON o.user_id = cl.operator_id
WHERE MBRContains(ST_MakeEnvelope(POINT(@lng - @dlng, @lat - @dlat), POINT(@lng + @dlng, @lat + @dlat)), cl.pt)
  AND cl.recorded_at > @cutoff AND o.status = 'available'
HAVING dist <= @r ORDER BY dist, cl.operator_id LIMIT 5;
"@
$planB = ((Invoke-Sql "$explainSetup`n$explainB" | Select-Object -Last 1) -replace '\\n', "`n").TrimEnd()
$planC = ((Invoke-Sql "$explainSetup`n$explainC" | Select-Object -Last 1) -replace '\\n', "`n").TrimEnd()

# Index configs for the write test. Each starts from "both indexes" and drops what it doesn't keep.
$writeConfigs = [ordered]@{
    "B-tree only"  = @{ Drop = @($dropSpatial);             Restore = @($addSpatial) }
    "Spatial only" = @{ Drop = @($dropBtree);               Restore = @($addBtree) }
    "Neither"      = @{ Drop = @($dropBtree, $dropSpatial); Restore = @($addBtree, $addSpatial) }
}
$writeSamples = @{}
foreach ($k in $writeConfigs.Keys) { $writeSamples[$k] = @() }
Invoke-Sql "CALL bench_updates($Updates, @ms)" | Out-Null   # warm-up
for ($r = 1; $r -le $Rounds; $r++) {
    $keys = @($writeConfigs.Keys)
    if ($r % 2 -eq 0) { [Array]::Reverse($keys) }
    foreach ($k in $keys) {
        Write-Host "  writes round $r of ${Rounds}: $k"
        $cfg = $writeConfigs[$k]
        Invoke-Sql (($cfg.Drop -join "; ") + "; $analyze") | Out-Null
        $ms = [double](Invoke-Sql "CALL bench_updates($Updates, @ms); SELECT @ms;" | Select-Object -Last 1)
        $writeSamples[$k] += $ms / $Updates
        Invoke-Sql (($cfg.Restore -join "; ") + "; $analyze") | Out-Null
    }
}
$writeRows = foreach ($k in $writeConfigs.Keys) {
    $median = Get-Median $writeSamples[$k]
    [pscustomobject]@{
        Indexes          = $k
        "ms per update"  = [Math]::Round($median, 4)
        "Updates per s"  = [Math]::Round(1000 / $median)
        "Round values"   = ($writeSamples[$k] | ForEach-Object { "{0:N4}" -f $_ }) -join ", "
    }
}

# --- Report ---------------------------------------------------------------------
$version = Invoke-Sql "SELECT VERSION()"
$pool    = [Math]::Round([double](Invoke-Sql "SELECT @@innodb_buffer_pool_size") / 1MB)
$cpu     = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
$ramGb   = [Math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$commit  = (& git -C $repoRoot rev-parse --short HEAD 2>$null)
$dirty   = if (& git -C $repoRoot status --porcelain 2>$null) { " (with uncommitted changes)" } else { "" }

$md = New-Object System.Text.StringBuilder
[void]$md.AppendLine("# Nearest-operator strategies: full scan vs B-tree box vs SPATIAL box")
[void]$md.AppendLine("")
[void]$md.AppendLine("Generated by ``database/perf/run_strategy_benchmark.ps1``. Don't edit by hand: rerun the script.")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Setting | Value |")
[void]$md.AppendLine("|---|---|")
[void]$md.AppendLine("| Date | $(Get-Date -Format 'yyyy-MM-dd HH:mm') |")
[void]$md.AppendLine("| Commit | $commit$dirty |")
[void]$md.AppendLine("| MySQL | $version, buffer pool $pool MB |")
[void]$md.AppendLine("| Machine | $cpu, $ramGb GB RAM |")
[void]$md.AppendLine("| Searches | nearest 5 operators; A on $FullScanSearches incidents once, B and C on $Searches incidents, median of $Rounds rounds |")
[void]$md.AppendLine("| Area | Alexandria, lat 31.10-31.32, lng 29.80-30.10; 5% of positions stale |")
[void]$md.AppendLine("")
[void]$md.AppendLine("A, B and C returned the same operators in every setup (checksums matched).")
[void]$md.AppendLine("")
[void]$md.AppendLine("## Search time (ms per search)")
[void]$md.AppendLine("")
[void]$md.AppendLine("Boxes = boxes tried per search before 5 operators were found (the radius doubles from 1 km).")
[void]$md.AppendLine("Reads = InnoDB handler reads per search (index entries and rows touched).")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Operators | Available | A full scan | B B-tree box | C spatial box | Boxes | Reads A | Reads B | Reads C |")
[void]$md.AppendLine("|---|---|---|---|---|---|---|---|---|")
foreach ($row in $searchRows) {
    [void]$md.AppendLine("| $($row.Operators) | $($row.Available) | $($row.'A full scan') | $($row.'B B-tree') | $($row.'C spatial') | $($row.Boxes) | $($row.'Reads A') | $($row.'Reads B') | $($row.'Reads C') |")
}
[void]$md.AppendLine("")
[void]$md.AppendLine("B and C round values (ms per search):")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Setup | Strategy | Round values |")
[void]$md.AppendLine("|---|---|---|")
foreach ($g in ($samples | Group-Object Setup, Variant)) {
    $vals = ($g.Group | Sort-Object Round | ForEach-Object { "{0:N2}" -f $_.Ms }) -join ", "
    [void]$md.AppendLine("| $($g.Group[0].Setup) | $($g.Group[0].Variant) | $vals |")
}
[void]$md.AppendLine("")
[void]$md.AppendLine(("## Location writes at {0:N0} operators" -f $maxN))
[void]$md.AppendLine("")
[void]$md.AppendLine("$Updates updates by primary key in one rolled-back transaction, median of $Rounds rounds.")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Indexes kept | ms per update | Updates per second | Round values |")
[void]$md.AppendLine("|---|---|---|---|")
foreach ($row in $writeRows) {
    [void]$md.AppendLine("| $($row.Indexes) | $($row.'ms per update') | $($row.'Updates per s') | $($row.'Round values') |")
}
[void]$md.AppendLine("")
[void]$md.AppendLine(("## EXPLAIN ANALYZE, 1 km box around incident 1, {0:N0} operators" -f $maxN))
[void]$md.AppendLine("")
[void]$md.AppendLine("B (B-tree box):")
[void]$md.AppendLine("")
[void]$md.AppendLine('```')
[void]$md.AppendLine($planB)
[void]$md.AppendLine('```')
[void]$md.AppendLine("")
[void]$md.AppendLine("C (SPATIAL box):")
[void]$md.AppendLine("")
[void]$md.AppendLine('```')
[void]$md.AppendLine($planC)
[void]$md.AppendLine('```')

[IO.File]::WriteAllText($resultsFile, $md.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$sw.Stop()
Write-Host ""
$searchRows | Format-Table Operators, Available, "A full scan", "B B-tree", "C spatial", Boxes -AutoSize | Out-String | Write-Host
$writeRows  | Format-Table Indexes, "ms per update", "Updates per s" -AutoSize | Out-String | Write-Host
Write-Host ("Done in {0:N0} s. Full report: {1}" -f $sw.Elapsed.TotalSeconds, $resultsFile)
