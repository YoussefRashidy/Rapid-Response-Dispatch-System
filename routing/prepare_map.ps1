<#
.SYNOPSIS
    Downloads the Egypt street map, prepares it for OSRM and starts the routing server.

.DESCRIPTION
    1. Downloads egypt-latest.osm.pbf (about 170 MB) from Geofabrik and checks it against its MD5 file.
    2. Runs the three OSRM preparation steps in Docker.
    3. Starts the 'osrm' service and waits until it returns a route in Alexandria.

    Everything is stored in routing/data, which git ignores. Steps that are already done are skipped.
    Needs Docker. Run it once; after that 'docker compose up -d osrm' is enough.

.EXAMPLE
    .\routing\prepare_map.ps1
.EXAMPLE
    .\routing\prepare_map.ps1 -Force     # download the newest map and prepare it again
#>
param(
    [string]$MapUrl = 'https://download.geofabrik.de/africa/egypt-latest.osm.pbf',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # the progress bar makes downloads much slower in Windows PowerShell

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dataDir = Join-Path $PSScriptRoot 'data'
$map = Join-Path $dataDir 'egypt.osm.pbf'
$done = Join-Path $dataDir 'prepared.txt' # written last, so an interrupted run is never taken as finished
$compose = @('compose', '--project-directory', $repoRoot)

function Invoke-Docker {
    & docker @args
    if ($LASTEXITCODE -ne 0) { throw "docker $($args -join ' ') failed." }
}

New-Item -ItemType Directory -Force -Path $dataDir | Out-Null

if ($Force -or -not (Test-Path -LiteralPath $map)) {
    Write-Host "Downloading $MapUrl ..."
    $partial = "$map.partial"
    Invoke-WebRequest -Uri $MapUrl -OutFile $partial -UseBasicParsing
    $md5File = Join-Path $dataDir 'egypt.md5'
    Invoke-WebRequest -Uri "$MapUrl.md5" -OutFile $md5File -UseBasicParsing
    $expected = ((Get-Content -Raw -LiteralPath $md5File) -split '\s+')[0]
    if ((Get-FileHash -LiteralPath $partial -Algorithm MD5).Hash -ne $expected) {
        throw 'The downloaded map does not match its MD5 file. Run the script again.'
    }
    Move-Item -Force -LiteralPath $partial -Destination $map
    Remove-Item -LiteralPath $done -ErrorAction SilentlyContinue
}

if ($Force -or -not (Test-Path -LiteralPath $done)) {
    Write-Host 'Preparing the map for car routes ...'
    Invoke-Docker @compose stop osrm
    Invoke-Docker @compose run --rm --no-deps osrm osrm-extract -p /opt/car.lua /data/egypt.osm.pbf
    Invoke-Docker @compose run --rm --no-deps osrm osrm-partition /data/egypt.osrm
    Invoke-Docker @compose run --rm --no-deps osrm osrm-customize /data/egypt.osrm
    Set-Content -LiteralPath $done -Value (Get-Date -Format 'yyyy-MM-dd HH:mm')
}

Invoke-Docker @compose up -d osrm
$address = (& docker @compose port osrm 5000) -replace '^0\.0\.0\.0', 'localhost'
$url = "http://$address/route/v1/driving/29.9000,31.1980;29.9187,31.2001"
for ($attempt = 1; $attempt -le 60; $attempt++) {
    try {
        $route = Invoke-RestMethod -Uri $url -TimeoutSec 5
        Write-Host "OSRM is ready at http://$address (test route: $([Math]::Round($route.routes[0].distance)) m)."
        return
    }
    catch { Start-Sleep -Seconds 1 }
}
throw "OSRM did not answer at http://$address. See 'docker compose logs osrm'."
