<#
Test server for the phone build (docs/PLAN.md, "Test server"). Made-up data only, never real customers.

Phone -> https://dhannow-site.vercel.app/api/* (Vercel rewrite) -> Cloudflare quick tunnel -> backend on this PC.
The APK only knows the Vercel URL, so a new tunnel URL needs a site deploy, not a new APK.

  scripts\run-demo.ps1         start, or restart the backend (needs the jar: mvn -pl navix-app -am package -DskipTests)
  scripts\run-demo.ps1 -Stop   stop the backend, the staff console and the tunnel

Secrets and logs: .demo\ (gitignored). Staff sign in at http://localhost:3000 with the password in .demo\secrets.json.
#>
param([switch]$Stop, [switch]$LocalOnly)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$demo = Join-Path $root '.demo'
$siteUrl = 'https://dhannow-site.vercel.app'
$tunnel = 'dhannow-tunnel'
$tunnelImage = 'cloudflare/cloudflared:2025.11.1'
$db = 'dhannow_test'

function Stop-Saved($name) {
    $file = Join-Path $demo "$name.pid"
    if (Test-Path $file) {
        & cmd /c "taskkill /PID $(Get-Content $file) /T /F >nul 2>&1"
        Remove-Item $file
    }
}

function Psql($sql, $database = $db) {
    $ErrorActionPreference = 'Continue'  # psql NOTICEs on stderr are not failures; the exit code is
    $out = & docker exec navix-postgres psql -U navix -d $database -v ON_ERROR_STOP=1 -Atc $sql
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $sql" }
    $out
}

function Wait-Url($url, $what, $seconds, $process = $null) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if ($process -and $process.HasExited) { throw "$what stopped while starting. See $demo\*.log" }
        try {
            if ((Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 5).StatusCode -eq 200) { return }
        } catch { Start-Sleep -Seconds 3 }
    }
    throw "$what did not answer at $url within $seconds s. See $demo\*.log"
}

New-Item -ItemType Directory -Force $demo | Out-Null
Stop-Saved 'backend'
Stop-Saved 'console'

if ($Stop) {
    & cmd /c "docker rm -f $tunnel >nul 2>&1"
    Write-Host 'Stopped.'
    exit 0
}

# --- Secrets, once
$secretsFile = Join-Path $demo 'secrets.json'
if (-not (Test-Path $secretsFile)) {
    $random = {
        $bytes = New-Object byte[] 32
        [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        [Convert]::ToBase64String($bytes).Replace('+', 'A').Replace('/', 'B').TrimEnd('=')
    }
    @{ authSecret = & $random; staffPassword = & $random } | ConvertTo-Json | Set-Content $secretsFile -Encoding ASCII
}
$secrets = Get-Content $secretsFile -Raw | ConvertFrom-Json

# --- Database: its own, so a local navix database is never touched
Push-Location $root
& cmd /c "docker compose up -d db >nul 2>&1"
Pop-Location
if (-not (Psql "select 1 from pg_database where datname='$db'" 'postgres')) {
    Psql "create database $db" 'postgres' | Out-Null
}

# --- Tunnel: kept across backend restarts, because a new one means a new URL
$tunnelUrl = $null
if (-not $LocalOnly) {
    $running = & cmd /c "docker inspect -f {{.State.Running}} $tunnel 2>nul"
    if ($running -ne 'true') {
        & cmd /c "docker rm -f $tunnel >nul 2>&1"
        & docker run -d --name $tunnel $tunnelImage tunnel --no-autoupdate --url http://host.docker.internal:8080 | Out-Null
    }
    for ($i = 0; $i -lt 30 -and -not $tunnelUrl; $i++) {
        $found = (& cmd /c "docker logs $tunnel 2>&1") | Select-String -Pattern 'https://[a-z0-9-]+\.trycloudflare\.com' | Select-Object -First 1
        if ($found) { $tunnelUrl = $found.Matches[0].Value } else { Start-Sleep -Seconds 2 }
    }
    if (-not $tunnelUrl) { throw 'The tunnel gave no URL. See: docker logs dhannow-tunnel' }
}

# --- Backend
$env:NAVIX_ENV = 'test'
# The S3 beans need credentials to construct and nothing here calls AWS: never this machine's real ones.
$env:AWS_ACCESS_KEY_ID = 'test'
$env:AWS_SECRET_ACCESS_KEY = 'test'
$env:DB_URL = "jdbc:postgresql://localhost:5433/$db"
$env:AUTH_SECRET = $secrets.authSecret
$env:NAVIX_SMS_MOCK = 'true'
$env:NAVIX_WHATSAPP_MOCK = 'true'
$env:NAVIX_EMAIL_PROVIDER = 'log'
$env:NAVIX_ESIGN_PROVIDER = 'mock'
$env:NAVIX_DIGIO_PROVIDER = 'mock'
$env:NAVIX_DIGIO_CLIENT_ID = 'test'
$env:NAVIX_DIGIO_CLIENT_SECRET = 'test'
$env:NAVIX_DIGIO_WEBHOOK_SECRET = 'test'
$env:NAVIX_DIGIO_CORPORATE_CONFIG_ID = 'test'
$env:NAVIX_VERIFICATION_CHAIN = 'mock'
$env:NAVIX_STAFF_MFA_ENFORCE = 'false'
$env:NAVIX_STORAGE_LOCAL_DIR = Join-Path $demo 'files'
$env:NAVIX_STORAGE_LOCAL_BASE_URL = if ($LocalOnly) { 'http://localhost:8080' } else { $siteUrl }
$env:NAVIX_SITE_BASE_URL = $siteUrl
$env:NAVIX_APP_MIN_VERSION = '0.1.0'
$env:NAVIX_APP_LATEST_VERSION = '0.1.0'
$jar = Join-Path $root 'backend\navix-app\target\navix-app-0.0.1-SNAPSHOT.jar'
$backend = Start-Process java -ArgumentList '-Xmx768m', '-Duser.timezone=UTC', '-jar', "`"$jar`"" -WorkingDirectory $demo -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $demo 'backend.log') -RedirectStandardError (Join-Path $demo 'backend.err.log')
$backend.Id | Set-Content (Join-Path $demo 'backend.pid')
Wait-Url 'http://localhost:8080/actuator/health' 'The backend' 240 $backend

# --- Test data. Onboarding is seeded paused; the staff rows have no password; the seeded pay-to details are
# navix's, so a tester must never see them as somewhere to send money.
Psql "update feature_flag set enabled = false where flag_key = 'onboarding-paused'" | Out-Null
Psql "update payment_settings set upi_id = 'dhannow-test@upi', account_name = 'DhanNow test account (do not pay)', account_number = '000000000000', ifsc = 'TEST0000001', bank_name = 'Test Bank'" | Out-Null
Psql "create extension if not exists pgcrypto" | Out-Null
Psql "update staff_user set status = 'ACTIVE', password_hash = crypt('$($secrets.staffPassword)', gen_salt('bf', 10)) where email like '%@navix.example'" | Out-Null

# --- Staff console, on this PC only
$envLocal = Join-Path $root 'web\.env.local'
@"
NEXT_PUBLIC_API_BASE_URL=http://localhost:3000/api
BACKEND_BASE_URL=http://localhost:8080
AUTH_SECRET=$($secrets.authSecret)
NEXT_PUBLIC_DEMO_MODE=false
"@ | Set-Content $envLocal -Encoding ASCII
$console = Start-Process npm.cmd -ArgumentList 'run', 'dev' -WorkingDirectory (Join-Path $root 'web') -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $demo 'console.log') -RedirectStandardError (Join-Path $demo 'console.err.log')
$console.Id | Set-Content (Join-Path $demo 'console.pid')

if ($LocalOnly) {
    Write-Host 'Up on this PC only: http://localhost:8080 (nothing public).'
    Write-Host "Staff console: http://localhost:3000 (for example deepa.iyer@navix.example; password in $secretsFile)"
    exit 0
}

# --- Point the site's /api at the tunnel, only when the URL changed
$savedUrlFile = Join-Path $demo 'tunnel-url.txt'
$savedUrl = if (Test-Path $savedUrlFile) { (Get-Content $savedUrlFile -Raw).Trim() } else { '' }
if ($savedUrl -ne $tunnelUrl) {
    # The site offers the in-memory demo APK for now (PLAN, Demo build). It never talks to this server.
    if (-not (Test-Path (Join-Path $root 'site\downloads\dhannow-test.apk'))) {
        Write-Warning 'The download page offers the demo APK, which does not use this server. To test through it, build the connected APK (API_BASE=https://dhannow-site.vercel.app) and point docs/brand.json app.preview at it.'
    }
    $config = Get-Content (Join-Path $root 'site\vercel.json') -Raw | ConvertFrom-Json
    $config.rewrites = @(@{ source = '/api/:path*'; destination = "$tunnelUrl/api/:path*" }) + @($config.rewrites)
    $configFile = Join-Path $demo 'vercel.json'
    # Without a BOM: Windows PowerShell's -Encoding utf8 adds one, which Vercel refuses.
    [IO.File]::WriteAllText($configFile, ($config | ConvertTo-Json -Depth 8))
    Push-Location (Join-Path $root 'site')
    & cmd /c "vercel deploy --prod --yes --local-config `"$configFile`" >`"$demo\vercel.log`" 2>&1"
    $deployed = $LASTEXITCODE
    Pop-Location
    if ($deployed -ne 0) { throw "Vercel deploy failed. See $demo\vercel.log" }
    $tunnelUrl | Set-Content $savedUrlFile
}
Wait-Url "$siteUrl/api/app/config" 'The public route' 60

Write-Host "Up: $siteUrl/api -> $tunnelUrl -> this PC."
Write-Host "Staff console: http://localhost:3000 (for example deepa.iyer@navix.example; password in $secretsFile)"
Write-Host 'Stop it with: scripts\run-demo.ps1 -Stop'
