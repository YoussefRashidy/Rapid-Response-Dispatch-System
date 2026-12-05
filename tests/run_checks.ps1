[CmdletBinding()]
param(
    [switch]$Docker,
    [string]$MySqlHost = '127.0.0.1',
    [int]$MySqlPort = 3306,
    [string]$AdminUser = 'root',
    [string]$DatabaseUser = 'dispatch',
    [string]$DatabasePassword = 'dispatch',
    [switch]$KeepDatabase
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$pythonExe = (Get-Command python.exe -ErrorAction Stop).Source
$mavenExe = (Get-Command mvn.cmd -ErrorAction Stop).Source
$dockerExe = $null
$mysqlExe = $null
$composeWasRunning = $false

$javaHomes = @()
if ($env:JAVA_HOME) { $javaHomes += $env:JAVA_HOME }
$pathJava = Get-Command java.exe -ErrorAction SilentlyContinue
if ($pathJava) { $javaHomes += (Split-Path (Split-Path $pathJava.Source -Parent) -Parent) }
foreach ($javaRoot in @((Join-Path $env:ProgramFiles 'Java'), (Join-Path $env:ProgramFiles 'Eclipse Adoptium'), (Join-Path $env:USERPROFILE '.jdks'))) {
    if (Test-Path -LiteralPath $javaRoot) {
        $javaHomes += Get-ChildItem -LiteralPath $javaRoot -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
    }
}
$javaHome25 = $null
foreach ($javaHome in ($javaHomes | Select-Object -Unique)) {
    $candidateJava = Join-Path $javaHome 'bin\java.exe'
    if (-not (Test-Path -LiteralPath $candidateJava)) { continue }
    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $candidateVersion = (& $candidateJava -version 2>&1) -join "`n"
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    if ($candidateVersion -match 'version "25\.') {
        $javaHome25 = $javaHome
        break
    }
}
if (-not $javaHome25) {
    throw 'Java 25 is required for Maven tests. Install JDK 25 or set JAVA_HOME to its installation directory.'
}

if ($Docker) {
    $dockerExe = (Get-Command docker.exe -ErrorAction Stop).Source
    $configOutput = & $dockerExe compose --project-directory $repoRoot config --format json 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read Docker Compose settings: $($configOutput -join ' ')"
    }
    $composeConfig = ($configOutput -join "`n") | ConvertFrom-Json
    $mysqlService = $composeConfig.services.mysql
    if (-not $mysqlService) { throw 'Docker Compose service "mysql" was not found.' }

    $AdminUser = 'root'
    $DatabaseUser = [string]$mysqlService.environment.MYSQL_USER
    $DatabasePassword = [string]$mysqlService.environment.MYSQL_PASSWORD
    $adminPassword = [string]$mysqlService.environment.MYSQL_ROOT_PASSWORD
    if (-not $DatabaseUser -or -not $DatabasePassword -or -not $adminPassword) {
        throw 'The mysql service must define MYSQL_USER, MYSQL_PASSWORD, and MYSQL_ROOT_PASSWORD.'
    }

    $publishedPort = $mysqlService.ports | Where-Object { $_.target -eq 3306 } | Select-Object -First 1
    if (-not $publishedPort) { throw 'The mysql service must publish container port 3306 for the Python test.' }
    $MySqlPort = [int]$publishedPort.published
    $portProbe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $MySqlPort)
    try {
        $portProbe.Start()
        $portAvailable = $true
    }
    catch {
        $portAvailable = $false
    }
    finally {
        $portProbe.Stop()
    }

    $overrideComposePort = -not $portAvailable
    if ($overrideComposePort) {
        $portProbe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0)
        $portProbe.Start()
        $MySqlPort = [int]$portProbe.LocalEndpoint.Port
        $portProbe.Stop()
        Write-Host "Configured port $($publishedPort.published) is busy; using available port $MySqlPort for this run."
    }

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $runningServices = & $dockerExe compose --project-directory $repoRoot ps --status running --services mysql 2>&1
        $runningServicesExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $composeWasRunning = $runningServicesExitCode -eq 0 -and $runningServices -contains 'mysql'

    Write-Host 'Starting the Docker Compose MySQL service.'
    # Compose writes normal progress messages to stderr; don't let Stop treat them as failures.
    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $hadDbPort = Test-Path Env:DB_PORT
    $previousDbPort = $env:DB_PORT
    try {
        if ($overrideComposePort) { $env:DB_PORT = "$MySqlPort" }
        $upOutput = & $dockerExe compose --project-directory $repoRoot up -d mysql 2>&1
        $upExitCode = $LASTEXITCODE
    }
    finally {
        if ($hadDbPort) { $env:DB_PORT = $previousDbPort }
        else { Remove-Item Env:DB_PORT -ErrorAction SilentlyContinue }
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $upOutput | ForEach-Object { Write-Host $_ }
    if ($upExitCode -ne 0) {
        throw 'Could not start Docker Compose MySQL. Start Docker Desktop, then run this command again.'
    }
}
else {
    $mysqlExe = (Get-Command mysql.exe -ErrorAction Stop).Source
    $adminPassword = $env:MYSQL_ADMIN_PASSWORD
    if ($null -eq $adminPassword) {
        $securePassword = Read-Host "MySQL administrator password for '$AdminUser'" -AsSecureString
        $adminPassword = [System.Net.NetworkCredential]::new('', $securePassword).Password
    }
}

if ($DatabaseUser -notmatch '^[A-Za-z0-9_]+$') {
    throw 'DatabaseUser may contain only letters, digits, and underscores.'
}

$testDatabase = 'dispatch_test_' + [guid]::NewGuid().ToString('N').Substring(0, 10)
$databaseCreated = $false
$trustFunctionCreatorsChanged = $false

function Invoke-MySql {
    param(
        [Parameter(Mandatory)][string]$Password,
        [Parameter(Mandatory)][string[]]$Arguments,
        [string]$InputText
    )

    if ($Docker) {
        $dockerArguments = @(
            'compose', '--project-directory', $repoRoot,
            'exec', '-T', '-e', "MYSQL_PWD=$Password", 'mysql', 'mysql'
        ) + $Arguments
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            if ($PSBoundParameters.ContainsKey('InputText')) {
                $output = $InputText | & $dockerExe @dockerArguments 2>&1
            }
            else {
                $output = & $dockerExe @dockerArguments 2>&1
            }
            $exitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    }
    else {
        $hadPassword = Test-Path Env:MYSQL_PWD
        $previousPassword = $env:MYSQL_PWD
        try {
            $env:MYSQL_PWD = $Password
            if ($PSBoundParameters.ContainsKey('InputText')) {
                $output = $InputText | & $mysqlExe @Arguments 2>&1
            }
            else {
                $output = & $mysqlExe @Arguments 2>&1
            }
        }
        finally {
            if ($hadPassword) { $env:MYSQL_PWD = $previousPassword }
            else { Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue }
        }
    }

    return [pscustomobject]@{
        ExitCode = if ($Docker) { $exitCode } else { $LASTEXITCODE }
        Output   = @($output)
    }
}

function Invoke-TestSqlFile {
    param([Parameter(Mandatory)][string]$RelativePath)

    $sqlPath = Join-Path $repoRoot $RelativePath
    Write-Host "Applying $RelativePath"
    $sql = Get-Content -Raw -LiteralPath $sqlPath
    $result = Invoke-MySql -Password $DatabasePassword -Arguments $clientArgs -InputText $sql
    $result.Output | ForEach-Object { Write-Host $_ }
    if ($result.ExitCode -ne 0) {
        throw "MySQL failed while applying $RelativePath (exit code $($result.ExitCode))."
    }
}

function Assert-EmptySqlResult {
    param([Parameter(Mandatory)][string]$RelativePath)

    $sqlPath = Join-Path $repoRoot $RelativePath
    Write-Host "Checking zero-row proof $RelativePath"
    $sql = Get-Content -Raw -LiteralPath $sqlPath
    $result = Invoke-MySql -Password $DatabasePassword -Arguments (@('--batch', '--skip-column-names') + $clientArgs) -InputText $sql
    if ($result.ExitCode -ne 0) {
        throw "MySQL failed while running $RelativePath (exit code $($result.ExitCode))."
    }
    $resultText = ($result.Output -join "`n").Trim()
    if ($resultText.Length -gt 0) {
        $result.Output | ForEach-Object { Write-Host $_ }
        throw "$RelativePath returned rows; the integrity check failed."
    }
    Write-Host 'PASS: zero rows.'
}

$adminArgs = if ($Docker) { @("--user=$AdminUser") } else { @("--host=$MySqlHost", "--port=$MySqlPort", "--user=$AdminUser") }
$versionArgs = @($adminArgs) + @('--batch', '--skip-column-names', '--execute', 'SELECT VERSION()')
$versionResult = $null
if ($Docker) {
    for ($attempt = 1; $attempt -le 30; $attempt++) {
        $versionResult = Invoke-MySql -Password $adminPassword -Arguments $versionArgs
        if ($versionResult.ExitCode -eq 0) { break }
        Start-Sleep -Seconds 2
    }
}
else {
    $versionResult = Invoke-MySql -Password $adminPassword -Arguments $versionArgs
}

try {
    if (-not $versionResult -or $versionResult.ExitCode -ne 0) {
        throw "Could not connect to MySQL as '$AdminUser': $($versionResult.Output -join ' ')"
    }
    $serverVersion = $versionResult.Output -join ''
    if ($serverVersion -match 'MariaDB') {
        throw "Oracle MySQL is required; server reported: $serverVersion"
    }
    $versionMatch = [regex]::Match($serverVersion, '(\d+)\.(\d+)\.(\d+)')
    if (-not $versionMatch.Success -or [version]::new([int]$versionMatch.Groups[1].Value, [int]$versionMatch.Groups[2].Value, [int]$versionMatch.Groups[3].Value) -lt [version]'8.0.16') {
        throw "MySQL 8.0.16 or newer is required. Server reported: $serverVersion"
    }
    Write-Host "Connected to MySQL $serverVersion."

    if ($Docker) {
        $trustSetting = Invoke-MySql -Password $adminPassword -Arguments (@($adminArgs) + @('--batch', '--skip-column-names', '--execute', 'SELECT @@GLOBAL.log_bin_trust_function_creators'))
        if ($trustSetting.ExitCode -ne 0) { throw 'Could not read MySQL binary-log function-creator setting.' }
        if (($trustSetting.Output -join '').Trim() -eq '0') {
            $settingResult = Invoke-MySql -Password $adminPassword -Arguments (@($adminArgs) + @('--execute', 'SET GLOBAL log_bin_trust_function_creators = 1'))
            if ($settingResult.ExitCode -ne 0) { throw 'Could not enable function creation for the local Docker test run.' }
            $trustFunctionCreatorsChanged = $true
        }
    }

    $createDatabaseSql = "CREATE DATABASE $testDatabase CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;"
    $created = Invoke-MySql -Password $adminPassword -Arguments $adminArgs -InputText $createDatabaseSql
    $created.Output | ForEach-Object { Write-Host $_ }
    if ($created.ExitCode -ne 0) { throw "Could not create disposable database '$testDatabase'." }
    $databaseCreated = $true

    $escapedUser = $DatabaseUser.Replace("'", "''")
    $escapedPassword = $DatabasePassword.Replace("'", "''")
    $grantSql = @"
CREATE USER IF NOT EXISTS '$escapedUser'@'%' IDENTIFIED BY '$escapedPassword';
GRANT ALL PRIVILEGES ON $testDatabase.* TO '$escapedUser'@'%';
"@
    $granted = Invoke-MySql -Password $adminPassword -Arguments $adminArgs -InputText $grantSql
    $granted.Output | ForEach-Object { Write-Host $_ }
    if ($granted.ExitCode -ne 0) { throw "Could not prepare '$DatabaseUser' for the disposable test database." }

    $clientArgs = if ($Docker) {
        @("--user=$DatabaseUser", "--database=$testDatabase")
    }
    else {
        @("--host=$MySqlHost", "--port=$MySqlPort", "--user=$DatabaseUser", "--database=$testDatabase")
    }
    $connected = Invoke-MySql -Password $DatabasePassword -Arguments ($clientArgs + @('--execute', 'SELECT 1'))
    if ($connected.ExitCode -ne 0) { throw "MySQL user '$DatabaseUser' could not connect to '$testDatabase'. Check its password." }

    $testMigrations = @(
        'V1__schema.sql',
        'V2__seed_priority_config.sql',
        'V3__procedures.sql',
        'V4__triggers.sql',
        'V6__make_current_locations_lat_lng_nullable.sql',
        'V7__drop_operators_last_seen_at.sql',
        'V8__integrity_constraints_and_triggers.sql'
    )
    foreach ($migration in $testMigrations) {
        Invoke-TestSqlFile "server/src/main/resources/db/migration/$migration"
    }

    Assert-EmptySqlResult 'database/proofs/zero_double_assignment.sql'
    Assert-EmptySqlResult 'database/proofs/drift_checks.sql'

    Write-Host 'Running duplicate/lifecycle rejection proof (1062 and two 1644 errors are expected).'
    $constraintSql = Get-Content -Raw -LiteralPath (Join-Path $repoRoot 'database/proofs/constraint_rejects_duplicate.sql')
    $constraintResult = Invoke-MySql -Password $DatabasePassword -Arguments (@('--force') + $clientArgs) -InputText $constraintSql
    $constraintText = $constraintResult.Output -join "`n"
    $constraintResult.Output | ForEach-Object { Write-Host $_ }
    $error1644Count = [regex]::Matches($constraintText, 'ERROR 1644').Count
    if ($constraintText -notmatch 'ERROR 1062' -or $error1644Count -lt 2) {
        throw 'Constraint proof did not show the expected 1062 and two 1644 errors.'
    }

    $venvPython = Join-Path $repoRoot '.venv\Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $venvPython)) {
        & $pythonExe -m venv (Join-Path $repoRoot '.venv')
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the local Python virtual environment.' }
    }
    & $venvPython -c 'import mysql.connector' 2>$null
    if ($LASTEXITCODE -ne 0) {
        & $venvPython -m pip install mysql-connector-python
        if ($LASTEXITCODE -ne 0) { throw 'Could not install mysql-connector-python.' }
    }

    $previousDbEnvironment = @{}
    foreach ($name in @('DB_HOST', 'DB_PORT', 'DB_USER', 'DB_PASSWORD', 'DB_NAME')) {
        $previousDbEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    try {
        $env:DB_HOST = $MySqlHost
        $env:DB_PORT = "$MySqlPort"
        $env:DB_USER = $DatabaseUser
        $env:DB_PASSWORD = $DatabasePassword
        $env:DB_NAME = $testDatabase
        Write-Host 'Running 50-thread real-procedure concurrency scenarios.'
        & $venvPython (Join-Path $repoRoot 'tests/concurrency/concurrency_test.py') --mode real --threads 50
        if ($LASTEXITCODE -ne 0) { throw 'The real-procedure concurrency test failed.' }
    }
    finally {
        foreach ($name in $previousDbEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $previousDbEnvironment[$name], 'Process')
        }
    }

    Write-Host 'Running Maven server tests.'
    $previousJavaHome = $env:JAVA_HOME
    $env:JAVA_HOME = $javaHome25
    Push-Location (Join-Path $repoRoot 'server')
    try {
        & $mavenExe test
        if ($LASTEXITCODE -ne 0) { throw 'Maven server tests failed.' }

        $apiPortProbe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0)
        $apiPortProbe.Start()
        $apiPort = [int]$apiPortProbe.LocalEndpoint.Port
        $apiPortProbe.Stop()

        $jwtSecret = 'dispatch-local-health-check-secret-2026'
        $jwtHeader = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"alg":"HS256","typ":"JWT"}')).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $jwtPayloadJson = @{ sub = '1'; role = 'admin'; iat = $now; exp = $now + 3600 } | ConvertTo-Json -Compress
        $jwtPayload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($jwtPayloadJson)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        $jwtSigningInput = "$jwtHeader.$jwtPayload"
        $hmac = [System.Security.Cryptography.HMACSHA256]::new([Text.Encoding]::UTF8.GetBytes($jwtSecret))
        try {
            $jwtSignature = [Convert]::ToBase64String($hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes($jwtSigningInput))).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        }
        finally {
            $hmac.Dispose()
        }
        $adminToken = "$jwtSigningInput.$jwtSignature"

        $apiEnvironmentNames = @('DB_URL', 'DB_USER', 'DB_PASSWORD', 'JWT_SECRET', 'SERVER_PORT')
        $previousApiEnvironment = @{}
        foreach ($name in $apiEnvironmentNames) {
            $previousApiEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $env:DB_URL = "jdbc:mysql://127.0.0.1:$MySqlPort/$testDatabase`?serverTimezone=UTC&allowPublicKeyRetrieval=true&useSSL=false"
        $env:DB_USER = $DatabaseUser
        $env:DB_PASSWORD = $DatabasePassword
        $env:JWT_SECRET = $jwtSecret
        $env:SERVER_PORT = "$apiPort"

        $serverLogBase = Join-Path (Get-Location).Path ('target\codex-health-' + [guid]::NewGuid().ToString('N'))
        $serverStdout = "$serverLogBase.out.log"
        $serverStderr = "$serverLogBase.err.log"
        $apiProcess = $null
        try {
            Write-Host "Starting the API for a live integrity check on port $apiPort."
            $apiProcess = Start-Process -FilePath $mavenExe -ArgumentList @('-Dspring-boot.run.fork=false', 'spring-boot:run') -WorkingDirectory (Get-Location).Path -WindowStyle Hidden -PassThru -RedirectStandardOutput $serverStdout -RedirectStandardError $serverStderr
            $healthyResponse = $false
            for ($attempt = 1; $attempt -le 90; $attempt++) {
                if ($apiProcess.HasExited) { break }
                try {
                    $health = Invoke-RestMethod -Uri "http://127.0.0.1:$apiPort/api/admin/integrity-check" -Headers @{ Authorization = "Bearer $adminToken" } -TimeoutSec 2
                    if ($health.healthy -eq $true) {
                        $healthyResponse = $true
                        break
                    }
                }
                catch {
                    Start-Sleep -Seconds 1
                }
            }
            if (-not $healthyResponse) {
                $serverLog = @((Get-Content -LiteralPath $serverStdout -Tail 30 -ErrorAction SilentlyContinue) + (Get-Content -LiteralPath $serverStderr -Tail 30 -ErrorAction SilentlyContinue)) -join "`n"
                throw "GET /api/admin/integrity-check did not return a healthy response. Server output: $serverLog"
            }
            Write-Host 'PASS: GET /api/admin/integrity-check returned HTTP 200 with healthy=true.'
        }
        finally {
            if ($apiProcess -and -not $apiProcess.HasExited) {
                & taskkill.exe /PID $apiProcess.Id /T /F 2>&1 | Out-Null
                [void]$apiProcess.WaitForExit(10000)
            }
            foreach ($name in $previousApiEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($name, $previousApiEnvironment[$name], 'Process')
            }
            Remove-Item -LiteralPath $serverStdout, $serverStderr -Force -ErrorAction SilentlyContinue
        }
    }
    finally {
        Pop-Location
        if ($null -eq $previousJavaHome) { Remove-Item Env:JAVA_HOME -ErrorAction SilentlyContinue }
        else { $env:JAVA_HOME = $previousJavaHome }
    }

    Write-Host "All project checks passed using '$testDatabase'."
}
finally {
    if ($databaseCreated -and $KeepDatabase) {
        Write-Host "Keeping test database '$testDatabase' as requested."
    }
    elseif ($databaseCreated) {
        $dropped = Invoke-MySql -Password $adminPassword -Arguments (@($adminArgs) + @('--execute', "DROP DATABASE $testDatabase;"))
        if ($dropped.ExitCode -ne 0) {
            Write-Warning "Checks ended, but disposable database '$testDatabase' could not be dropped."
        }
        else {
            Write-Host "Dropped disposable test database '$testDatabase'."
        }
    }

    if ($trustFunctionCreatorsChanged) {
        $restored = Invoke-MySql -Password $adminPassword -Arguments (@($adminArgs) + @('--execute', 'SET GLOBAL log_bin_trust_function_creators = 0'))
        if ($restored.ExitCode -ne 0) { Write-Warning 'Could not restore the original MySQL function-creator setting.' }
    }

    if ($Docker -and -not $composeWasRunning) {
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $stopOutput = & $dockerExe compose --project-directory $repoRoot stop mysql 2>&1
            $stopExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        if ($stopExitCode -ne 0) { Write-Warning "Could not stop the Docker Compose MySQL service: $($stopOutput -join ' ')" }
        else { Write-Host 'Stopped the Docker Compose MySQL service started by this run.' }
    }
}
