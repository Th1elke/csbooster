param([int]$Port, [string]$Token, [switch]$Dev)
# Servidor local do CS2 Booster Pro. Só aceita conexões de 127.0.0.1 com o token da sessão.
$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $Dev) { exit 1 }

. (Join-Path $PSScriptRoot 'engine.ps1')
$UiDir = Join-Path $PSScriptRoot 'ui'
$script:GameSeen = $false

# ---------------------------------------------------------------- Medidores ao vivo (em segundo plano)
# Só trabalham enquanto a tela pede dados ao vivo.
$script:Live = [hashtable]::Synchronized(@{ Wanted = [datetime]::MinValue; Cpu = $null; Gpu = $null })
function Start-Sampler([scriptblock]$Script) {
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $rs.SessionStateProxy.SetVariable('Live', $script:Live)
    $ps = [powershell]::Create(); $ps.Runspace = $rs; [void]$ps.AddScript($Script); [void]$ps.BeginInvoke()
}
Start-Sampler {
    $c = $null; try { $c = New-Object Diagnostics.PerformanceCounter('Processor', '% Processor Time', '_Total'); [void]$c.NextValue() } catch { }
    while ($true) {
        if (((Get-Date) - $Live.Wanted).TotalSeconds -gt 12) { Start-Sleep -Milliseconds 800; continue }
        try { if ($c) { $Live.Cpu = [int][math]::Min(100, $c.NextValue()) } else { $Live.Cpu = [int](Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average } } catch { }
        Start-Sleep -Milliseconds 1500
    }
}
Start-Sampler {
    $nv = (Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue).Source
    if (-not $nv) { foreach ($p in "$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") { if (Test-Path -LiteralPath $p) { $nv = $p; break } } }
    $ctrs = @(); $listedAt = [datetime]::MinValue
    while ($true) {
        if (((Get-Date) - $Live.Wanted).TotalSeconds -gt 12) { Start-Sleep -Milliseconds 800; continue }
        try {
            if ($nv) {
                $o = & $nv --query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total '--format=csv,noheader,nounits' 2>$null | Select-Object -First 1
                $p = $o -split ',\s*'; if ($p.Count -ge 4) { $Live.Gpu = @{ util = [int]$p[0]; temp = [int]$p[1]; vramUsed = [int]$p[2]; vramTotal = [int]$p[3] } }
            } else {
                # contadores "GPU Engine" (listar as instâncias é lento: refaz só a cada 60 s)
                if (-not $ctrs -or ((Get-Date) - $listedAt).TotalSeconds -gt 60) {
                    foreach ($c in $ctrs) { try { $c.Dispose() } catch { } }
                    $names = @((New-Object Diagnostics.PerformanceCounterCategory('GPU Engine')).GetInstanceNames() | Where-Object { $_ -like '*engtype_3D*' })
                    $ctrs = @(foreach ($n in $names) { try { New-Object Diagnostics.PerformanceCounter('GPU Engine', 'Utilization Percentage', $n, $true) } catch { } })
                    foreach ($c in $ctrs) { try { [void]$c.NextValue() } catch { } }
                    $listedAt = Get-Date
                }
                $sum = 0; foreach ($c in $ctrs) { try { $sum += $c.NextValue() } catch { } }
                $Live.Gpu = @{ util = [int][math]::Min(100, $sum); temp = $null; vramUsed = $null; vramTotal = $null }
            }
        } catch { }
        Start-Sleep -Milliseconds 1500
    }
}

# ---------------------------------------------------------------- Consultas pesadas em processo filho
# Rodam em outro processo com limite de tempo: se o Windows travar numa delas, o app continua vivo.
$script:Cache = @{}
function Invoke-Child([string]$Expr, [int]$TimeoutSec = 40) {
    $id = [guid]::NewGuid().ToString('N')
    $job = Join-Path $script:DataDir "job_$id.ps1"
    $out = Join-Path $script:DataDir "job_$id.json"
    $code = @"
`$env:GB_LIGHT = '1'
. '$PSScriptRoot\engine.ps1'
`$r = & { $Expr }
[IO.File]::WriteAllText('$out', (ConvertTo-Json -InputObject `$r -Depth 8 -Compress), (New-Object Text.UTF8Encoding `$false))
"@
    [IO.File]::WriteAllText($job, $code, (New-Object Text.UTF8Encoding $true))
    try {
        $p = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$job`"" -WindowStyle Hidden -PassThru
        if (-not $p.WaitForExit($TimeoutSec * 1000)) { try { $p.Kill() } catch { }; throw 'A verificação demorou demais e foi cancelada. Tente de novo.' }
        if (-not (Test-Path -LiteralPath $out)) { throw 'A verificação falhou.' }
        [IO.File]::ReadAllText($out) | ConvertFrom-Json
    } finally {
        Remove-Item -LiteralPath $job, $out -Force -ErrorAction SilentlyContinue
    }
}
function Get-CachedChild([string]$Key, [string]$Expr, [int]$Ttl) {
    $c = $script:Cache[$Key]
    if ($c -and $Ttl -gt 0 -and ((Get-Date) - $c.At).TotalSeconds -lt $Ttl) { return $c.Data }
    $d = Invoke-Child $Expr
    if ($Ttl -gt 0) { $script:Cache[$Key] = @{ At = Get-Date; Data = $d } }
    $d
}

# ---------------------------------------------------------------- Operações
function Invoke-Tweak([string]$Id, [bool]$On) {
    $t = Get-TweakById $Id
    if (-not $t) { throw "Ajuste desconhecido: $Id" }
    if ($t.Needs -eq 'cs2' -and -not $script:Cs2Exe) { throw 'CS2 não encontrado na Steam.' }
    if ($On) { Enable-Tweak $t } else { Disable-Tweak $t }
}

function Set-GameMode([bool]$On) {
    $cfg = Get-Config
    $notes = @()
    if ($On) {
        $enabled = @()
        $states = Get-TweakStates
        foreach ($t in ($script:Tweaks | Where-Object { $_.Game -and $_.Pack })) {
            $s = $states[$t.Id]
            if (-not $s.avail -or $s.on) { continue }
            try { Enable-Tweak $t; $enabled += $t.Id } catch { $notes += "$($t.Name): $($_.Exception.Message)" }
        }
        $apps = Close-BackgroundApps
        $ram = $null; try { $ram = Clear-StandbyMemory } catch { $notes += $_.Exception.Message }
        ipconfig /flushdns | Out-Null
        $cfg.gameMode = @{ on = $true; ids = $enabled }
        Save-Config $cfg
        Write-Log 'Modo Jogo ligado'
        return @{ enabled = $enabled; apps = $apps; ram = $ram; notes = $notes }
    }
    foreach ($id in @($cfg.gameMode.ids)) {
        $t = Get-TweakById $id
        if ($t) { try { Disable-Tweak $t } catch { $notes += "$($t.Name): $($_.Exception.Message)" } }
    }
    $cfg.gameMode = @{ on = $false; ids = @() }
    Save-Config $cfg
    Write-Log 'Modo Jogo desligado'
    @{ notes = $notes }
}

function Invoke-Util([string]$Action) {
    switch ($Action) {
        'flushdns'      { ipconfig /flushdns | Out-Null; 'Cache DNS limpo.' }
        'renew-ip'      { ipconfig /release | Out-Null; ipconfig /renew | Out-Null; 'IP renovado.' }
        'winsock'       { netsh winsock reset | Out-Null; 'Winsock redefinido. Reinicie o PC para concluir.' }
        'restart-explorer' { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; Start-Sleep 1; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }; 'Explorer reiniciado.' }
        'restart-audio' { Restart-Service -Name AudioEndpointBuilder -Force; Restart-Service -Name Audiosrv -Force; 'Serviço de áudio reiniciado.' }
        'open-cleanmgr' { Start-Process cleanmgr.exe; 'Aberto.' }
        'open-msinfo'   { Start-Process msinfo32.exe; 'Aberto.' }
        'open-restore'  { Start-Process rstrui.exe; 'Aberto.' }
        'open-startup'  { Start-Process 'taskmgr.exe' -ArgumentList '/0 /startup'; 'Aberto.' }
        'open-data'     { Start-Process explorer.exe $script:DataDir; 'Aberto.' }
        'sfc'           { Start-Process cmd.exe -ArgumentList '/k', 'sfc /scannow'; 'SFC iniciado em uma janela.' }
        'dism'          { Start-Process cmd.exe -ArgumentList '/k', 'DISM /Online /Cleanup-Image /RestoreHealth'; 'DISM iniciado em uma janela.' }
        'chkdsk'        { Start-Process cmd.exe -ArgumentList '/k', 'chkdsk'; 'CHKDSK (somente leitura) iniciado em uma janela.' }
        default         { throw "Ação desconhecida: $Action" }
    }
}

function Invoke-Api([string]$Route, $body) {
    switch ($Route) {
        'ping' {
            $cfg = Get-Config
            if ($cfg.autoOffGame -and $cfg.gameMode.on) {
                $running = Test-Cs2Running
                if ($running) { $script:GameSeen = $true }
                elseif ($script:GameSeen) { $script:GameSeen = $false; [void](Set-GameMode $false); return @{ ok = $true; gameModeEnded = $true } }
            }
            return @{ ok = $true; cs2Running = (Test-Cs2Running) }
        }
        'bootstrap' {
            return @{
                admin = $isAdmin; dev = [bool]$Dev; config = (Get-Config); cs2 = @{ found = [bool]$script:Cs2Exe; exe = $script:Cs2Exe; running = (Test-Cs2Running) }
                tweaks = @($script:Tweaks | ForEach-Object { @{ id = $_.Id; cat = $_.Cat; name = $_.Name; desc = $_.Desc; pack = $_.Pack; game = $_.Game; adv = $_.Adv; reboot = $_.Reboot; needs = $_.Needs } })
            }
        }
        'states' { return @{ states = (Get-TweakStates) } }
        'tweak' {
            Invoke-Tweak ([string]$body.id) ([bool]$body.on)
            $t = Get-TweakById $body.id
            return @{ ok = $true; reboot = ($t.Reboot -and [bool]$body.on); states = (Get-TweakStates) }
        }
        'pack' {
            $done = @(); $errs = @(); $states = Get-TweakStates
            foreach ($t in ($script:Tweaks | Where-Object { $_.Pack })) {
                if (-not $states[$t.Id].avail -or $states[$t.Id].on) { continue }
                try { Enable-Tweak $t; $done += $t.Name } catch { $errs += "$($t.Name): $($_.Exception.Message)" }
            }
            return @{ applied = $done; errors = $errs; states = (Get-TweakStates) }
        }
        'live' {
            $script:Live.Wanted = Get-Date
            $r = Get-LiveStats
            $r.cpu = $script:Live.Cpu; $r.gpu = $script:Live.Gpu; $r.ready = ($null -ne $script:Live.Cpu)
            return $r
        }
        'hw'       { return (Get-CachedChild 'hw' 'Get-HardwareInfo' 120) }
        'bios'     { return (Get-CachedChild 'bios' '@{ checks = @(Get-BiosChecks); hw = (Get-HardwareInfo) }' 120) }
        'analysis' {
            $a = Invoke-Child 'Get-Analysis' 60
            $cfg = Get-Config; $cfg.lastScore = $a.score; $cfg.lastScoreAt = $a.at; Save-Config $cfg
            return $a
        }
        'clean/scan' {
            return (Invoke-Child '@{ items = @(Get-CleanTargets | ForEach-Object { @{ id = $_.Id; name = $_.Name; bytes = (Get-DirBytes $_) } }) }' 90)
        }
        'clean/run' {
            $ids = @($body.ids); $res = @(); $total = [int64]0
            foreach ($t in (Get-CleanTargets | Where-Object { $ids -contains $_.Id })) {
                $freed = Invoke-CleanTarget $t; $total += $freed
                $res += @{ id = $t.Id; name = $t.Name; freed = $freed }
            }
            Write-Log ("Limpeza: {0:N0} MB liberados" -f ($total / 1MB))
            return @{ results = $res; total = $total }
        }
        'ram' { return (Clear-StandbyMemory) }
        'games' { return @{ games = @(Get-SteamGames); cs2 = @{ found = [bool]$script:Cs2Exe; running = (Test-Cs2Running) } } }
        'launch' {
            $id = [string]$body.appid
            if ($id -notmatch '^\d+$') { throw 'appid inválido' }
            # via explorer: o jogo não herda o modo administrador do app
            Start-Process explorer.exe "steam://rungameid/$id"
            return @{ ok = $true }
        }
        'gamemode' { return (Set-GameMode ([bool]$body.on)) }
        'apps/get' { return @{ text = [IO.File]::ReadAllText($script:AppsFile, [Text.Encoding]::UTF8) } }   # ReadAllText: texto puro (Get-Content anexa propriedades que explodem no JSON)
        'apps/set' { Set-Content -LiteralPath $script:AppsFile -Value ([string]$body.text) -Encoding UTF8; return @{ ok = $true } }
        'restore/list' {
            $pts = @(); try { $pts = @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber -Descending | Select-Object -First 15 | ForEach-Object { @{ seq = $_.SequenceNumber; name = $_.Description; date = ([Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime)).ToString('dd/MM/yyyy HH:mm') } }) } catch { }
            $b = Read-Backup
            $tracked = @($script:Tweaks | Where-Object { $b.Tweaks.ContainsKey($_.Id) -or ($_.Custom -and $b.Power.Created) } | ForEach-Object { @{ id = $_.Id; name = $_.Name } })
            return @{ points = $pts; tracked = $tracked }
        }
        'restore/create' {
            Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
            Checkpoint-Computer -Description 'CS2 Booster' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
            Set-ConfigValue 'restoreAsked' $true
            Write-Log 'Ponto de restauração criado'
            return @{ ok = $true }
        }
        'restore/undoall' {
            $b = Read-Backup; $n = 0; $errs = @()
            foreach ($t in $script:Tweaks) {
                if ($b.Tweaks.ContainsKey($t.Id) -or ($t.Custom -and $b.Power.Created)) { try { Disable-Tweak $t; $n++ } catch { $errs += "$($t.Name): $($_.Exception.Message)" } }
            }
            $cfg = Get-Config; $cfg.gameMode = @{ on = $false; ids = @() }; Save-Config $cfg
            return @{ undone = $n; errors = $errs; states = (Get-TweakStates) }
        }
        'util' { return @{ message = (Invoke-Util ([string]$body.action)) } }
        'power/list' { return @{ plans = @(Get-PowerPlans) } }
        'power/set' {
            $g = [string]$body.guid
            if ($g -notmatch "^$($script:GuidRx)$") { throw 'GUID inválido' }
            powercfg /setactive $g | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'Não foi possível trocar o plano.' }
            return @{ plans = @(Get-PowerPlans) }
        }
        'bloat/list'   { return (Invoke-Child '@{ items = @(Get-BloatInstalled) }' 60) }
        'bloat/remove' { return @{ removed = @(Remove-Bloat @($body.ids)) } }
        'config/set' {
            $cfg = Get-Config
            foreach ($k in 'userName', 'theme', 'autoRamMin', 'autoOffGame', 'restoreAsked') {
                if ($body.PSObject.Properties[$k]) { $cfg[$k] = $body.$k }
            }
            if ($cfg.theme -notin 'padrao', 'cs2', 'valorant') { $cfg.theme = 'padrao' }
            Save-Config $cfg
            return @{ config = $cfg }
        }
        'log' {
            $lines = @(); if (Test-Path -LiteralPath $script:LogFile) { $all = [IO.File]::ReadAllLines($script:LogFile, [Text.Encoding]::UTF8); $lines = @($all | Select-Object -Last 150 | ForEach-Object { [string]$_ }) }
            return @{ lines = $lines }
        }
        'bye' { $script:Quit = $true; return @{ ok = $true } }
        default { throw "Rota desconhecida: $Route" }
    }
}

# ---------------------------------------------------------------- HTTP
$Mime = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.svg' = 'image/svg+xml'; '.png' = 'image/png'; '.ico' = 'image/x-icon' }

function Send-Bytes($res, [int]$Code, [string]$Type, [byte[]]$Bytes) {
    $res.StatusCode = $Code; $res.ContentType = $Type
    $res.Headers.Add('Cache-Control', 'no-store'); $res.Headers.Add('X-Content-Type-Options', 'nosniff')
    $res.ContentLength64 = $Bytes.Length
    $res.OutputStream.Write($Bytes, 0, $Bytes.Length)
}
function Send-Json($res, [int]$Code, $obj) {
    Send-Bytes $res $Code 'application/json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 8 -Compress)))
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()
if ($Dev) { Write-Host "DEV http://127.0.0.1:$Port/#$Token" }
Write-Log "Servidor iniciado (porta $Port, admin=$isAdmin)"

$script:Quit = $false
$started = Get-Date; $last = Get-Date; $seen = $false
try {
    while (-not $script:Quit) {
        $task = $listener.GetContextAsync()
        while (-not $task.AsyncWaitHandle.WaitOne(1000)) {
            if ($Dev) { continue }
            $idle = ((Get-Date) - $last).TotalSeconds
            if (($seen -and $idle -gt 30) -or (-not $seen -and ((Get-Date) - $started).TotalSeconds -gt 120)) { $script:Quit = $true; break }
        }
        if ($script:Quit) { break }
        $ctx = $task.Result; $req = $ctx.Request; $res = $ctx.Response
        try {
            if ($req.Headers['Host'] -ne "127.0.0.1:$Port") { Send-Json $res 403 @{ error = 'host' }; continue }
            $path = $req.Url.AbsolutePath
            if ($path.StartsWith('/api/')) {
                $tok = $req.Headers['X-Token']; if (-not $tok) { $tok = $req.QueryString['t'] }
                if ($tok -ne $Token) { Send-Json $res 403 @{ error = 'token' }; continue }
                $body = $null
                if ($req.HasEntityBody) { $raw = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd(); if ($raw) { $body = $raw | ConvertFrom-Json } }
                $seen = $true
                if ($env:GB_TRACE) { Write-Log "> $path" }
                try { $out = Invoke-Api $path.Substring(5) $body; Send-Json $res 200 $out; if ($env:GB_TRACE) { Write-Log "< $path" } }
                catch { Write-Log "ERRO $path : $($_.Exception.Message)"; Send-Json $res 500 @{ error = $_.Exception.Message } }
            } else {
                if ($path -eq '/') { $path = '/index.html' }
                $file = [IO.Path]::GetFullPath((Join-Path $UiDir ($path.TrimStart('/') -replace '/', '\')))
                if ($file.StartsWith($UiDir + '\', [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $file -PathType Leaf)) {
                    $type = $Mime[[IO.Path]::GetExtension($file).ToLower()]; if (-not $type) { $type = 'application/octet-stream' }
                    Send-Bytes $res 200 $type ([IO.File]::ReadAllBytes($file))
                } else { Send-Json $res 404 @{ error = 'not found' } }
            }
        } catch { try { Send-Json $res 500 @{ error = $_.Exception.Message } } catch { } }
        finally { try { $res.Close() } catch { }; $last = Get-Date }
    }
} finally { $listener.Stop(); Write-Log 'Servidor encerrado' }
