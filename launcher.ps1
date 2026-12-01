# Abre o CS2 Booster Pro: sobe o servidor como administrador e abre a janela (sem admin) no Edge.
$ErrorActionPreference = 'Stop'
$srv = Join-Path $PSScriptRoot 'server.ps1'

# porta livre + token aleatório da sessão
$l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
$bytes = New-Object byte[] 24; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$token = ([BitConverter]::ToString($bytes) -replace '-', '').ToLower()

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$psArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$srv`" -Port $port -Token $token"
if ($isAdmin) { Start-Process powershell.exe -ArgumentList $psArgs -WindowStyle Hidden }
else { Start-Process powershell.exe -ArgumentList $psArgs -Verb RunAs -WindowStyle Hidden }

# espera o servidor responder
$ok = $false
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    try { $c = New-Object Net.Sockets.TcpClient; $c.Connect('127.0.0.1', $port); $c.Close(); $ok = $true; break } catch { }
}
if (-not $ok) { exit 1 }

$url = "http://127.0.0.1:$port/#$token"
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction SilentlyContinue).'(default)'
if (-not $edge) { $edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" }
if (-not (Test-Path -LiteralPath $edge)) { $edge = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" }
if (Test-Path -LiteralPath $edge) {
    $profile = Join-Path $env:LOCALAPPDATA 'CS2BoosterPro\profile'
    Start-Process $edge -ArgumentList "--app=$url", "--user-data-dir=`"$profile`"", '--window-size=1240,820', '--no-first-run', '--disable-extensions'
} else {
    Start-Process $url
}
