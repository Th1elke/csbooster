# ============================================================================
#  CS2 Booster Pro - motor (ajustes, backup, limpeza, hardware, jogos)
#  Não toca no processo do jogo nem em arquivos do jogo/anticheat.
# ============================================================================

$script:Root    = $PSScriptRoot
$script:DataDir = if ($env:GB_DATA) { $env:GB_DATA } else { Join-Path $PSScriptRoot 'data' }
if (-not (Test-Path -LiteralPath $script:DataDir)) { New-Item -ItemType Directory -Path $script:DataDir -Force | Out-Null }
$script:BackupFile = Join-Path $script:DataDir 'backup.json'
$script:ConfigFile = Join-Path $script:DataDir 'config.json'
$script:AppsFile   = Join-Path $script:DataDir 'apps-para-fechar.txt'
$script:LogFile    = Join-Path $script:DataDir 'log.txt'

$script:GuidRx       = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
$script:BalancedGuid = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:FsoFlag      = 'DISABLEDXMAXIMIZEDWINDOWEDMODE'
$script:ProtectedRx  = '^(cs2|steam.*|gamersclub.*|gc.*|.*anticheat.*|explorer|csrss|wininit|winlogon|lsass|services|svchost|dwm|smss|system|registry|audiodg|fontdrvhost|powershell|msedge)$'

# ---------------------------------------------------------------- Log / config
function Write-Log([string]$Message) {
    try { Add-Content -LiteralPath $script:LogFile -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8 } catch { }
}

function ConvertTo-Hash($o) {
    if ($null -eq $o) { return $null }
    if ($o -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hash $p.Value }
        return $h
    }
    if ($o -is [System.Collections.IEnumerable] -and $o -isnot [string]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $o) { [void]$list.Add((ConvertTo-Hash $i)) }
        return , $list.ToArray()
    }
    $o
}

function Get-Config {
    $c = @{ userName = ''; theme = 'padrao'; autoRamMin = 0; autoOffGame = $false; gameMode = @{ on = $false; ids = @() }; lastScore = $null; lastScoreAt = $null; restoreAsked = $false }
    if (Test-Path -LiteralPath $script:ConfigFile) {
        try {
            $saved = ConvertTo-Hash (Get-Content -LiteralPath $script:ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json)
            foreach ($k in $saved.Keys) { $c[$k] = $saved[$k] }
        } catch { }
    }
    $c
}
function Save-Config($c) { $c | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $script:ConfigFile -Encoding UTF8 }
function Set-ConfigValue([string]$Key, $Value) { $c = Get-Config; $c[$Key] = $Value; Save-Config $c }

# ---------------------------------------------------------------- Backup (por ajuste)
function Read-Backup {
    $b = $null
    if (Test-Path -LiteralPath $script:BackupFile) {
        try { $b = ConvertTo-Hash (Get-Content -LiteralPath $script:BackupFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { $b = $null }
    }
    if (-not $b) { $b = @{} }
    if (-not $b.Tweaks) { $b.Tweaks = @{} }
    if (-not $b.Power)  { $b.Power  = @{ Prev = $null; Created = $null } }
    $b
}
function Save-Backup($b) {
    if ($b.Tweaks.Count -eq 0 -and -not $b.Power.Created) { Remove-Item -LiteralPath $script:BackupFile -Force -ErrorAction SilentlyContinue; return }
    $b | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $script:BackupFile -Encoding UTF8
}

# ---------------------------------------------------------------- Registro
function Get-RegVal([string]$Path, [string]$Name) {
    try { (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop).$Name } catch { $null }
}
function Set-RegVal([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord') {
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}
function Remove-RegVal([string]$Path, [string]$Name) {
    if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue }
}
function Test-Same($Cur, $Want) { ($null -ne $Cur) -and ("$Cur" -eq "$Want") }

function Set-SvcMode([string]$Name, [string]$Mode) {
    if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) { return }
    $map = @{ Auto = 'Automatic'; Manual = 'Manual'; Disabled = 'Disabled' }
    Set-Service -Name $Name -StartupType $map[$Mode] -ErrorAction Stop
    if ($Mode -eq 'Disabled') { Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue }
}

# ---------------------------------------------------------------- Localizar o CS2 / Steam
function Get-SteamLibraries {
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return @() }
    $steam = $steam -replace '/', '\'
    $libs = @($steam)
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw -Encoding UTF8), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
    }
    @($libs | Group-Object { $_.ToLower().TrimEnd('') } | ForEach-Object { $_.Group[0] } | Where-Object { Test-Path -LiteralPath $_ })
}

function Find-CS2Exe {
    foreach ($lib in (Get-SteamLibraries)) {
        $exe = Join-Path $lib 'steamapps\common\Counter-Strike Global Offensive\game\bin\win64\cs2.exe'
        if (Test-Path -LiteralPath $exe) { return (Resolve-Path -LiteralPath $exe).ProviderPath }
    }
    $null
}
$script:Cs2Exe = Find-CS2Exe

# ---------------------------------------------------------------- Plano de energia
function Get-ActiveSchemeGuid { $o = (powercfg /getactivescheme) -join ' '; if ($o -match $script:GuidRx) { $Matches[0] } else { $null } }

function Get-PowerPlans {
    $active = Get-ActiveSchemeGuid
    $plans = @()
    foreach ($line in (powercfg /list)) {
        if ($line -match "($($script:GuidRx))\s+\((.+?)\)") { $plans += @{ guid = $Matches[1]; name = $Matches[2]; active = ($Matches[1] -eq $active) } }
    }
    $plans
}

# ---------------------------------------------------------------- Definição dos ajustes
$script:Tweaks = @()
function New-Reg([string]$P, [string]$N, $V, $D = $null) {
    [pscustomobject]@{ P = $P; N = $N; V = $V; T = $(if ($V -is [string]) { 'String' } else { 'DWord' }); D = $D }
}
function New-Svc([string]$N, [string]$V = 'Disabled', [string]$D = 'Auto') { [pscustomobject]@{ N = $N; V = $V; D = $D } }
function New-Tweak {
    param([string]$Id, [string]$Cat, [string]$Name, [string]$Desc, $Reg = @(), $Svc = @(),
        [switch]$Pack, [switch]$Game, [switch]$Adv, [switch]$Reboot, [switch]$Custom, [string]$Needs = '',
        [scriptblock]$Test, [scriptblock]$On, [scriptblock]$Off, [scriptblock]$OffFix, [scriptblock]$After)
    $script:Tweaks += [pscustomobject]@{ Id = $Id; Cat = $Cat; Name = $Name; Desc = $Desc; Reg = $Reg; Svc = @($Svc)
        Pack = [bool]$Pack; Game = [bool]$Game; Adv = [bool]$Adv; Reboot = [bool]$Reboot; Custom = [bool]$Custom; Needs = $Needs
        Test = $Test; On = $On; Off = $Off; OffFix = $OffFix; After = $After }
}

$HK = 'HKCU:\'; $HM = 'HKLM:\'
$pol    = "${HM}SOFTWARE\Policies\Microsoft\Windows"
$adv    = "${HK}Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
$ifeo   = "${HM}SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\cs2.exe\PerfOptions"
$layers = "${HK}Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers"
$gpuPrf = "${HK}Software\Microsoft\DirectX\UserGpuPreferences"
$sysprof = "${HM}SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"

# --- Privacidade
New-Tweak 'priv-activity' 'Privacidade' 'Desativar histórico de atividades' 'Impede o Windows de coletar e enviar sua linha do tempo de atividades para a Microsoft.' -Pack -Reg @(
    (New-Reg "$pol\System" 'EnableActivityFeed' 0), (New-Reg "$pol\System" 'PublishUserActivities' 0), (New-Reg "$pol\System" 'UploadUserActivities' 0))
New-Tweak 'priv-telemetry' 'Privacidade' 'Desativar telemetria' 'Desativa a coleta de dados de diagnóstico e o serviço DiagTrack, reduzindo atividade em segundo plano.' -Pack -Reg @(
    (New-Reg "$pol\DataCollection" 'AllowTelemetry' 0)) -Svc @((New-Svc 'DiagTrack' 'Disabled' 'Auto'))
New-Tweak 'priv-location' 'Privacidade' 'Desativar rastreamento de localização' 'Desativa o rastreamento de localização do Windows.' -Reg @((New-Reg "$pol\LocationAndSensors" 'DisableLocation' 1))
New-Tweak 'priv-copilot' 'Privacidade' 'Desativar o Copilot' 'Desliga o recurso Windows Copilot (não faz nada se ele não estiver instalado).' -Reg @((New-Reg "${HK}Software\Policies\Microsoft\Windows\WindowsCopilot" 'TurnOffWindowsCopilot' 1))
New-Tweak 'priv-recall' 'Privacidade' 'Desativar o Windows Recall' 'Impede a análise de dados por IA e os instantâneos do Recall.' -Reg @((New-Reg "$pol\WindowsAI" 'DisableAIDataAnalysis' 1))
New-Tweak 'priv-bing' 'Privacidade' 'Remover integração com o Bing' 'Tira as sugestões da web da pesquisa do menu Iniciar.' -Reg @((New-Reg "${HK}Software\Policies\Microsoft\Windows\Explorer" 'DisableSearchBoxSuggestions' 1))
New-Tweak 'priv-adid' 'Privacidade' 'Desativar ID de publicidade' 'Impede apps de usarem seu ID de publicidade para anúncios direcionados.' -Pack -Reg @((New-Reg "${HK}Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" 'Enabled' 0 1))
New-Tweak 'priv-bgapps' 'Privacidade' 'Desativar apps da Store em segundo plano' 'Impede que apps da Microsoft Store rodem em segundo plano e gastem CPU e rede.' -Reg @((New-Reg "${HK}Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" 'GlobalUserDisabled' 1 0))

# --- Desempenho / Jogos
New-Tweak 'perf-menudelay' 'Desempenho' 'Delay de menu zero' 'Os menus do Windows abrem na hora, sem o atraso padrão de 400 ms.' -Pack -Reg @((New-Reg "${HK}Control Panel\Desktop" 'MenuShowDelay' '0' '400'))
New-Tweak 'perf-visualfx' 'Desempenho' 'Otimizar efeitos visuais' 'Ajusta os efeitos visuais do Windows para desempenho (menos animações).' -Reg @((New-Reg "${HK}Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" 'VisualFXSetting' 2 0))
New-Tweak 'perf-gamemode' 'Jogos' 'Modo de Jogo do Windows' 'Liga o Modo de Jogo, que prioriza o jogo e evita atualizações do Windows durante a partida.' -Pack -Game -Reg @(
    (New-Reg "${HK}Software\Microsoft\GameBar" 'AutoGameModeEnabled' 1), (New-Reg "${HK}Software\Microsoft\GameBar" 'AllowAutoGameMode' 1))
New-Tweak 'perf-gamedvr' 'Jogos' 'Desligar gravação do Xbox Game Bar' 'Desliga a captura em segundo plano do Xbox, que usa GPU e causa stutter.' -Pack -Game -Reg @(
    (New-Reg "${HK}System\GameConfigStore" 'GameDVR_Enabled' 0 1), (New-Reg "${HK}Software\Microsoft\Windows\CurrentVersion\GameDVR" 'AppCaptureEnabled' 0 1))
New-Tweak 'perf-fse' 'Jogos' 'Desativar otimização de tela cheia (global)' 'Faz os jogos em tela cheia usarem o modo exclusivo clássico, sem a camada do Windows.' -Reg @(
    (New-Reg "${HK}System\GameConfigStore" 'GameDVR_FSEBehaviorMode' 2 0), (New-Reg "${HK}System\GameConfigStore" 'GameDVR_HonorUserFSEBehaviorMode' 1 0))
New-Tweak 'perf-mmcss' 'Jogos' 'Agendador multimídia para jogos (MMCSS)' 'Dá mais prioridade de CPU/GPU a jogos e tira o limite de rede do Windows.' -Pack -Game -Reg @(
    (New-Reg $sysprof 'SystemResponsiveness' 0 20), (New-Reg $sysprof 'NetworkThrottlingIndex' -1 10),
    (New-Reg "$sysprof\Tasks\Games" 'GPU Priority' 8 2), (New-Reg "$sysprof\Tasks\Games" 'Priority' 6 2),
    (New-Reg "$sysprof\Tasks\Games" 'Scheduling Category' 'High' 'Medium'), (New-Reg "$sysprof\Tasks\Games" 'SFIO Priority' 'High' 'Normal'))
New-Tweak 'perf-fastboot' 'Desempenho' 'Desativar inicialização rápida' 'Faz o desligamento ser completo, evitando problemas de drivers e estado antigo.' -Reboot -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\Session Manager\Power" 'HiberbootEnabled' 0 1))

# --- Jogos (CS2) - dependem do caminho do cs2.exe
New-Tweak 'cs2-power' 'Jogos' 'Plano de energia Desempenho Máximo' 'Tira a economia de energia da CPU. Ao desligar, volta para o plano que você usava antes.' -Pack -Game -Custom `
    -Test { param($b) $a = Get-ActiveSchemeGuid; ($b.Power.Created -and $a -eq $b.Power.Created) -or (((powercfg /getactivescheme) -join ' ') -match 'Ultimate|M[aá]ximo|Alto [Dd]esempenho|High performance|CS2 Booster') } `
    -On { param($b) Enable-PerformancePlan $b } -Off { param($b) Disable-PerformancePlan $b }
New-Tweak 'cs2-priority' 'Jogos' 'Prioridade de CPU alta para o CS2' 'O próprio Windows abre o cs2.exe em prioridade Alta (vale na próxima vez que o jogo abrir).' -Pack -Game -Reg @((New-Reg $ifeo 'CpuPriorityClass' 3)) `
    -After { foreach ($k in $ifeo, (Split-Path $ifeo)) { if (Test-Path -LiteralPath $k) { $i = Get-Item -LiteralPath $k; if ($i.ValueCount -eq 0 -and $i.SubKeyCount -eq 0) { Remove-Item -LiteralPath $k -Force } } } }
New-Tweak 'cs2-gpu' 'Jogos' 'Usar a placa de vídeo dedicada no CS2' 'Para notebooks com GPU integrada + dedicada. Em PC com uma placa só, não muda nada.' -Pack -Game -Needs 'cs2' `
    -Reg { @((New-Reg $gpuPrf $script:Cs2Exe 'GpuPreference=2;')) }
New-Tweak 'cs2-fso' 'Jogos' 'Desativar otimizações de tela cheia no CS2' 'Em alguns PCs reduz o input lag, em outros não muda nada. Teste com e sem.' -Needs 'cs2' `
    -Reg { $cur = Get-RegVal $layers $script:Cs2Exe; $v = if (-not $cur) { "~ $($script:FsoFlag)" } elseif ($cur -notmatch $script:FsoFlag) { "$($cur.Trim()) $($script:FsoFlag)" } else { $cur }; @((New-Reg $layers $script:Cs2Exe $v)) } `
    -OffFix { $cur = Get-RegVal $layers $script:Cs2Exe; if ($cur) { $rest = ($cur -replace " ?$($script:FsoFlag)", '').Trim(); if ($rest -eq '' -or $rest -eq '~') { Remove-RegVal $layers $script:Cs2Exe } else { Set-RegVal $layers $script:Cs2Exe $rest 'String' } } }

# --- Rede
New-Tweak 'net-delivery' 'Rede' 'Desativar Delivery Optimization' 'Impede que o Windows use sua banda de upload para distribuir atualizações para outros PCs.' -Pack -Reg @((New-Reg "${HM}SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config" 'DODownloadMode' 0))
New-Tweak 'net-ipv4' 'Rede' 'Preferir IPv4 em vez de IPv6' 'Prefere IPv4 na resolução de nomes, o que pode reduzir atrasos de conexão em algumas redes.' -Reboot -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" 'DisabledComponents' 32))

# --- Aparência
New-Tweak 'ui-dark' 'Aparência' 'Modo escuro' 'Ativa o tema escuro do Windows e dos aplicativos.' -Reg @(
    (New-Reg "${HK}Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" 'AppsUseLightTheme' 0 1), (New-Reg "${HK}Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" 'SystemUsesLightTheme' 0 1))
New-Tweak 'ui-ext' 'Aparência' 'Mostrar extensões de arquivos' 'Mostra .exe, .txt etc. no Explorer, útil para não abrir arquivo disfarçado.' -Reg @((New-Reg $adv 'HideFileExt' 0 1))
New-Tweak 'ui-hidden' 'Aparência' 'Mostrar arquivos ocultos' 'Mostra pastas e arquivos ocultos no Explorer.' -Reg @((New-Reg $adv 'Hidden' 1 2))
New-Tweak 'ui-seconds' 'Aparência' 'Relógio com segundos' 'Mostra os segundos no relógio da barra de tarefas.' -Reg @((New-Reg $adv 'ShowSecondsInSystemClock' 1 0))
New-Tweak 'ui-taskview' 'Aparência' 'Ocultar Visão de Tarefas' 'Tira o botão de Visão de Tarefas da barra.' -Reg @((New-Reg $adv 'ShowTaskViewButton' 0 1))
New-Tweak 'ui-taskbar-left' 'Aparência' 'Barra de tarefas à esquerda' 'Alinha os ícones da barra de tarefas à esquerda (Windows 11).' -Reg @((New-Reg $adv 'TaskbarAl' 0 1))

# --- Sistema
New-Tweak 'sys-endtask' 'Sistema' 'Encerrar tarefa com o botão direito' 'Adiciona "Encerrar tarefa" ao menu da barra de tarefas.' -Reg @((New-Reg "$adv\TaskbarDeveloperSettings" 'TaskbarEndTask' 1 0))
New-Tweak 'sys-longpaths' 'Sistema' 'Habilitar caminhos longos' 'Permite caminhos de arquivo com mais de 260 caracteres.' -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\FileSystem" 'LongPathsEnabled' 1 0))
New-Tweak 'sys-bsod' 'Sistema' 'Tela azul detalhada' 'Mostra os detalhes técnicos do erro quando o Windows trava.' -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\CrashControl" 'DisplayParameters' 1 0))

# --- Hardware
New-Tweak 'hw-hags' 'Hardware' 'Agendamento de GPU por hardware (HAGS)' 'Deixa a GPU gerenciar a própria memória de vídeo. Pode reduzir latência em placas recentes.' -Reboot -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\GraphicsDrivers" 'HwSchMode' 2))
New-Tweak 'hw-mouseaccel' 'Hardware' 'Desligar aceleração do mouse' 'Faz o cursor andar de forma proporcional ao movimento da mão (mira consistente).' -Reg @(
    (New-Reg "${HK}Control Panel\Mouse" 'MouseSpeed' '0' '1'), (New-Reg "${HK}Control Panel\Mouse" 'MouseThreshold1' '0' '6'), (New-Reg "${HK}Control Panel\Mouse" 'MouseThreshold2' '0' '10'))
New-Tweak 'hw-sticky' 'Hardware' 'Desativar Teclas de Aderência' 'Evita a janela das Teclas de Aderência ao apertar Shift várias vezes no jogo.' -Reg @((New-Reg "${HK}Control Panel\Accessibility\StickyKeys" 'Flags' '506' '510'))
New-Tweak 'hw-keyboard' 'Hardware' 'Repetição do teclado no máximo' 'Reduz o atraso e acelera a repetição de teclas.' -Reg @((New-Reg "${HK}Control Panel\Keyboard" 'KeyboardDelay' '0' '1'), (New-Reg "${HK}Control Panel\Keyboard" 'KeyboardSpeed' '31' '31'))
New-Tweak 'hw-lastaccess' 'Hardware' 'Desativar registro de último acesso do NTFS' 'O disco deixa de gravar a data de último acesso de cada arquivo lido.' -Reboot -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\FileSystem" 'NtfsDisableLastAccessUpdate' 1 -2147483646))

# --- Avançados (ficam atrás de um bloqueio na interface)
New-Tweak 'adv-mpo' 'Hardware' 'Desativar MPO (Multiplane Overlay)' 'Resolve flicker e stutter em alguns monitores/drivers. Só use se tiver esse problema.' -Adv -Reboot -Reg @((New-Reg "${HM}SOFTWARE\Microsoft\Windows\Dwm" 'OverlayTestMode' 5))
New-Tweak 'adv-prio' 'Hardware' 'Separação de prioridade Win32' 'Dá mais fatias de CPU ao programa em primeiro plano (valor 0x26).' -Adv -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\PriorityControl" 'Win32PrioritySeparation' 38 2))
New-Tweak 'adv-timer' 'Hardware' 'Resolução de timer global' 'Permite que cada programa peça timer de alta resolução (Windows 11).' -Adv -Reboot -Reg @((New-Reg "${HM}SYSTEM\CurrentControlSet\Control\Session Manager\kernel" 'GlobalTimerResolutionRequests' 1))
New-Tweak 'adv-sysmain' 'Hardware' 'Desativar SysMain (Superfetch)' 'Para o serviço que pré-carrega apps na RAM. Útil em SSD; em HD pode piorar.' -Adv -Svc @((New-Svc 'SysMain' 'Disabled' 'Auto'))

# ---------------------------------------------------------------- Operações com ajustes
function Get-TweakById([string]$Id) { $script:Tweaks | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }

function Get-TweakRegEntries($t) {
    if ($t.Reg -is [scriptblock]) { if ($t.Needs -eq 'cs2' -and -not $script:Cs2Exe) { return @() }; return @(& $t.Reg) }
    @($t.Reg)
}

function Test-TweakOn($t, $b) {
    if ($t.Custom) { return [bool](& $t.Test $b) }
    $ents = @(Get-TweakRegEntries $t)
    if ($ents.Count -eq 0 -and $t.Svc.Count -eq 0) { return $false }
    foreach ($e in $ents) { if (-not (Test-Same (Get-RegVal $e.P $e.N) $e.V)) { return $false } }
    foreach ($s in $t.Svc) { $m = $script:SvcMode[$s.N]; if ($m -and $m -ne $s.V) { return $false } }
    $true
}

function Get-TweakStates {
    $script:SvcMode = @{}
    try { Get-CimInstance Win32_Service -ErrorAction Stop | ForEach-Object { $script:SvcMode[$_.Name] = $_.StartMode } } catch { }
    $b = Read-Backup
    $out = @{}
    foreach ($t in $script:Tweaks) {
        $avail = -not ($t.Needs -eq 'cs2' -and -not $script:Cs2Exe)
        $on = $false; if ($avail) { try { $on = Test-TweakOn $t $b } catch { $on = $false } }
        $tracked = if ($t.Custom) { [bool]$b.Power.Created } else { $b.Tweaks.ContainsKey($t.Id) }
        $out[$t.Id] = @{ on = $on; tracked = $tracked; avail = $avail }
    }
    $out
}

function Enable-Tweak($t) {
    $b = Read-Backup
    try {
        if ($t.Custom) { & $t.On $b; return }
        if (-not $b.Tweaks.ContainsKey($t.Id)) { $b.Tweaks[$t.Id] = @{ Reg = @(); Svc = @() } }
        $rec = $b.Tweaks[$t.Id]
        foreach ($e in (Get-TweakRegEntries $t)) {
            if (-not (@($rec.Reg) | Where-Object { $_.P -eq $e.P -and $_.N -eq $e.N })) {
                $cur = Get-RegVal $e.P $e.N; $kind = $null
                if ($null -ne $cur) { $kind = (Get-Item -LiteralPath $e.P).GetValueKind($e.N).ToString() }
                $rec.Reg = @($rec.Reg) + , @{ P = $e.P; N = $e.N; Ex = ($null -ne $cur); Prev = $cur; Kind = $kind }
            }
            Set-RegVal $e.P $e.N $e.V $e.T
        }
        foreach ($s in $t.Svc) {
            $svc = Get-CimInstance Win32_Service -Filter "Name='$($s.N)'" -ErrorAction SilentlyContinue
            if (-not $svc) { continue }
            if (-not (@($rec.Svc) | Where-Object { $_.N -eq $s.N })) { $rec.Svc = @($rec.Svc) + , @{ N = $s.N; Prev = $svc.StartMode } }
            Set-SvcMode $s.N $s.V
        }
    } finally { Save-Backup $b }
    Write-Log "Ligou: $($t.Id)"
}

function Disable-Tweak($t) {
    $b = Read-Backup
    try {
        if ($t.Custom) { & $t.Off $b; return }
        $rec = $b.Tweaks[$t.Id]
        if ($rec -and (@($rec.Reg).Count -gt 0 -or @($rec.Svc).Count -gt 0)) {
            foreach ($r in @($rec.Reg)) {
                if ($r.Ex) { Set-RegVal $r.P $r.N $r.Prev $r.Kind } else { Remove-RegVal $r.P $r.N }
            }
            foreach ($s in @($rec.Svc)) { Set-SvcMode $s.N $s.Prev }
        } else {
            # Sem backup (já estava ligado antes): volta ao padrão do Windows
            if ($t.OffFix) { & $t.OffFix } else {
                foreach ($e in (Get-TweakRegEntries $t)) { if ($null -eq $e.D) { Remove-RegVal $e.P $e.N } else { Set-RegVal $e.P $e.N $e.D $e.T } }
            }
            foreach ($s in $t.Svc) { Set-SvcMode $s.N $s.D }
        }
        $b.Tweaks.Remove($t.Id)
        if ($t.After) { & $t.After }
    } finally { Save-Backup $b }
    Write-Log "Desligou: $($t.Id)"
}

function Enable-PerformancePlan($b) {
    if (-not $b.Power.Prev) { $b.Power.Prev = Get-ActiveSchemeGuid }
    if ($b.Power.Created -and ((powercfg /list) -join ' ') -match [regex]::Escape($b.Power.Created)) {
        powercfg /setactive $b.Power.Created | Out-Null
        if ($LASTEXITCODE -eq 0) { return }
    }
    foreach ($base in 'e9a42b02-d5df-448d-aa00-03f14749eb61', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') {
        $o = (powercfg -duplicatescheme $base) -join ' '
        if ($LASTEXITCODE -ne 0 -or $o -notmatch $script:GuidRx) { continue }
        $new = $Matches[0]
        powercfg /changename $new 'CS2 Booster' 'Criado pelo CS2 Booster' | Out-Null
        powercfg /setactive $new | Out-Null
        if ($LASTEXITCODE -eq 0) { $b.Power.Created = $new; return }
        powercfg /delete $new | Out-Null
    }
    if (-not $b.Power.Created) { $b.Power.Prev = $null }
    throw 'Este PC não aceita plano de alto desempenho (comum em notebooks). Use Configurações > Energia > Modo de energia: Melhor desempenho.'
}
function Disable-PerformancePlan($b) {
    $target = if ($b.Power.Prev) { $b.Power.Prev } else { $script:BalancedGuid }
    powercfg /setactive $target | Out-Null
    if ($LASTEXITCODE -ne 0) { powercfg /setactive $script:BalancedGuid | Out-Null }
    if ($b.Power.Created) { powercfg /delete $b.Power.Created | Out-Null }
    $b.Power = @{ Prev = $null; Created = $null }
}

# ---------------------------------------------------------------- Apps em segundo plano / RAM
$script:DefaultApps = @'
# Processos que o CS2 Booster fecha ao ligar o Modo Jogo.
# Um nome por linha, sem ".exe". Linhas com # são ignoradas.
# Steam, CS2 e GamersClub NUNCA são fechados, mesmo se estiverem aqui.

OneDrive
Teams
ms-teams
PhoneExperienceHost
Widgets
GameBar
GameBarFTServer
EpicGamesLauncher
EADesktop
Battle.net
CCXProcess
AdobeCollabSync

# Tire o # da frente para fechar também:
# Spotify
# Discord
# chrome
# msedge
'@
if (-not (Test-Path -LiteralPath $script:AppsFile)) { Set-Content -LiteralPath $script:AppsFile -Value $script:DefaultApps -Encoding UTF8 }

function Close-BackgroundApps {
    $names = Get-Content -LiteralPath $script:AppsFile -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') } | ForEach-Object { $_ -replace '\.exe$', '' }
    $freed = 0; $closed = @(); $skipped = @()
    foreach ($n in $names) {
        if ($n -match $script:ProtectedRx) { $skipped += $n; continue }
        $procs = @(Get-Process -Name $n -ErrorAction SilentlyContinue)
        if ($procs.Count -eq 0) { continue }
        $freed += ($procs | Measure-Object WorkingSet64 -Sum).Sum
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        $closed += $n
    }
    Write-Log "Apps fechados: $($closed -join ', ')"
    @{ closed = $closed; skipped = $skipped; freedMB = [math]::Round($freed / 1MB) }
}

if (-not $env:GB_LIGHT -and -not ('CSBoostMem' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CSBoostMem {
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    struct TokPriv { public int Count; public long Luid; public int Attr; }
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr process, int access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool LookupPrivilegeValue(string system, string name, out long luid);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TokPriv state, int len, IntPtr prev, IntPtr retLen);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int cls, ref int info, int len);
    static void EnablePrivilege(string name) {
        IntPtr tok;
        if (!OpenProcessToken(GetCurrentProcess(), 0x28, out tok)) return;
        try {
            TokPriv tp = new TokPriv(); tp.Count = 1; tp.Attr = 2;
            if (LookupPrivilegeValue(null, name, out tp.Luid)) AdjustTokenPrivileges(tok, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero);
        } finally { CloseHandle(tok); }
    }
    public static int PurgeStandbyList() {
        EnablePrivilege("SeProfileSingleProcessPrivilege");
        int command = 4;
        return NtSetSystemInformation(80, ref command, sizeof(int));
    }
}
'@
}

function Clear-StandbyMemory {
    $before = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
    $status = [CSBoostMem]::PurgeStandbyList()
    $after  = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
    if ($status -ne 0) { throw ("Não foi possível limpar a RAM (NTSTATUS 0x{0:X8}). Abra o app como administrador." -f $status) }
    Write-Log 'RAM em espera limpa'
    @{ beforeMB = [math]::Round($before / 1KB); afterMB = [math]::Round($after / 1KB) }
}

# ---------------------------------------------------------------- Limpeza
function Get-CleanTargets {
    @(
        @{ Id = 'tempUser'; Name = 'Arquivos temporários do usuário'; Paths = @($env:TEMP); Filter = '*' }
        @{ Id = 'tempWin';  Name = 'Arquivos temporários do Windows'; Paths = @("$env:SystemRoot\Temp"); Filter = '*' }
        @{ Id = 'wu';       Name = 'Cache do Windows Update'; Paths = @("$env:SystemRoot\SoftwareDistribution\Download"); Filter = '*'; Service = 'wuauserv' }
        @{ Id = 'thumbs';   Name = 'Cache de miniaturas'; Paths = @("$env:LOCALAPPDATA\Microsoft\Windows\Explorer"); Filter = 'thumbcache_*.db' }
        @{ Id = 'dumps';    Name = 'Relatórios de erro e despejos de memória'; Paths = @("$env:LOCALAPPDATA\CrashDumps", "$env:SystemRoot\Minidump"); Filter = '*' }
        @{ Id = 'browsers'; Name = 'Cache de navegadores (Chrome, Edge, Firefox)'; Filter = '*'
           Paths = @("$env:LOCALAPPDATA\Google\Chrome\User Data\*\Cache\Cache_Data", "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\Cache\Cache_Data", "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles\*\cache2\entries") }
        @{ Id = 'recycle';  Name = 'Lixeira'; Special = 'recycle' }
    )
}

function Get-DirBytes($target) {
    if ($target.Special -eq 'recycle') {
        try { $sum = 0; foreach ($i in (New-Object -ComObject Shell.Application).NameSpace(0xA).Items()) { $sum += [int64]$i.ExtendedProperty('Size') }; return $sum } catch { return 0 }
    }
    $sum = [int64]0
    foreach ($p in $target.Paths) {
        foreach ($d in @(Get-Item -Path $p -ErrorAction SilentlyContinue)) {
            $m = Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Force -Filter $target.Filter -ErrorAction SilentlyContinue | Measure-Object Length -Sum
            if ($m.Sum) { $sum += [int64]$m.Sum }
        }
    }
    $sum
}

function Invoke-CleanTarget($target) {
    $before = Get-DirBytes $target
    if ($target.Special -eq 'recycle') { Clear-RecycleBin -Force -ErrorAction SilentlyContinue; return $before }
    $wasRunning = $false
    if ($target.Service) { $svc = Get-Service $target.Service -ErrorAction SilentlyContinue; if ($svc -and $svc.Status -eq 'Running') { $wasRunning = $true; Stop-Service $target.Service -Force -ErrorAction SilentlyContinue } }
    try {
        foreach ($p in $target.Paths) {
            foreach ($d in @(Get-Item -Path $p -ErrorAction SilentlyContinue)) {
                Get-ChildItem -LiteralPath $d.FullName -Force -Filter $target.Filter -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } finally { if ($wasRunning) { Start-Service $target.Service -ErrorAction SilentlyContinue } }
    $after = Get-DirBytes $target
    [math]::Max(0, $before - $after)
}

# ---------------------------------------------------------------- Hardware / BIOS
function Get-LiveStats {
    # RAM e disco são instantâneos. CPU e GPU vêm do coletor em segundo plano do servidor.
    Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
    $ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
    $totalMB = [math]::Round($ci.TotalPhysicalMemory / 1MB); $freeMB = [math]::Round($ci.AvailablePhysicalMemory / 1MB)
    $d = New-Object IO.DriveInfo($env:SystemDrive.TrimEnd(':'))
    @{
        ramPct = [int](100 * ($totalMB - $freeMB) / $totalMB); ramUsedMB = $totalMB - $freeMB; ramTotalMB = $totalMB
        diskPct = [int](100 * ($d.TotalSize - $d.AvailableFreeSpace) / $d.TotalSize); diskFreeGB = [math]::Round($d.AvailableFreeSpace / 1GB, 1); diskTotalGB = [math]::Round($d.TotalSize / 1GB)
    }
}

function Get-HardwareInfoRaw {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic|Remote|Virtual' } | ForEach-Object { $_.Name })
    $os = Get-CimInstance Win32_OperatingSystem
    $bb = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
    $disk = $null; try { $disk = (Get-PhysicalDisk -ErrorAction Stop | Select-Object -First 1).FriendlyName } catch { }
    if (-not $disk) { $disk = (Get-CimInstance Win32_DiskDrive | Select-Object -First 1).Model }
    @{
        cpu = $cpu.Name.Trim(); cores = $cpu.NumberOfCores; threads = $cpu.NumberOfLogicalProcessors; gpus = $gpus
        ramGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1); disk = $disk; os = ($os.Caption -replace 'Microsoft ', ''); build = $os.BuildNumber
        board = ("$($bb.Manufacturer) $($bb.Product)").Trim(); biosVersion = $bios.SMBIOSBIOSVersion; biosDate = $(if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { '' })
        bootTime = $os.LastBootUpTime
    }
}

function Get-BiosChecksRaw {
    $items = @()
    $sb = Get-RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' 'UEFISecureBootEnabled'
    $fw = Get-RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control' 'PEFirmwareType'
    if (-not $fw -and $null -ne $sb) { $fw = 2 }   # a chave de Secure Boot só existe em UEFI
    if (-not $fw) { try { $fw = if ((bcdedit /enum '{current}') -match 'winload\.efi') { 2 } else { 1 } } catch { } }
    $items += @{ id = 'uefi'; name = 'Modo UEFI'; state = $(if ($fw -eq 2) { 'ok' } elseif ($fw -eq 1) { 'bad' } else { 'unknown' }); value = $(if ($fw -eq 2) { 'UEFI' } elseif ($fw -eq 1) { 'BIOS legado (CSM)' } else { 'não foi possível ler' }); note = 'Necessário para Secure Boot.' }
    $items += @{ id = 'secureboot'; name = 'Secure Boot'; state = $(if ($sb -eq 1) { 'ok' } elseif ($sb -eq 0) { 'bad' } else { 'unknown' }); value = $(if ($sb -eq 1) { 'Ativado' } elseif ($sb -eq 0) { 'Desativado' } else { 'não suportado/indisponível' }); note = 'Ligue na BIOS (Boot > Secure Boot).' }
    $tpm = $null; try { $tpm = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop | Select-Object -First 1 } catch { }
    if ($tpm) {
        $v = ($tpm.SpecVersion -split ',')[0].Trim()
        $items += @{ id = 'tpm'; name = 'TPM 2.0'; state = $(if ($v -like '2.*' -and $tpm.IsEnabled_InitialValue) { 'ok' } else { 'bad' }); value = "Versão $v" + $(if (-not $tpm.IsEnabled_InitialValue) { ' (desativado)' } else { '' }); note = 'Na BIOS aparece como fTPM (AMD), PTT (Intel) ou Security Device.' }
    } else {
        $items += @{ id = 'tpm'; name = 'TPM 2.0'; state = 'unknown'; value = 'não detectado (ou abra como administrador)'; note = 'Na BIOS aparece como fTPM (AMD), PTT (Intel) ou Security Device.' }
    }
    $gpt = $null; try { $part = Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop; $gpt = (Get-Disk -Number $part.DiskNumber).PartitionStyle } catch { }
    $items += @{ id = 'gpt'; name = 'Disco do sistema em GPT'; state = $(if ($gpt -eq 'GPT') { 'ok' } elseif ($gpt) { 'bad' } else { 'unknown' }); value = $(if ($gpt) { "$gpt" } else { 'não foi possível ler' }); note = 'Necessário para UEFI/Secure Boot.' }
    $mi = Get-RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
    $items += @{ id = 'hvci'; name = 'Integridade de memória'; state = 'info'; value = $(if ($mi -eq 1) { 'Ativada' } else { 'Desativada' }); note = 'Só informativo. Confira no site da GamersClub se esse requisito mudou.' }
    $items
}

$script:HwCache = $null; $script:BiosCache = $null; $script:BiosAt = [datetime]::MinValue
function Get-HardwareInfo {
    if (-not $script:HwCache) { $script:HwCache = Get-HardwareInfoRaw }
    $h = @{} + $script:HwCache
    $h.uptimeDays = [math]::Round(((Get-Date) - $script:HwCache.bootTime).TotalDays, 1)
    $h.Remove('bootTime'); $h
}
function Get-BiosChecks {
    if (-not $script:BiosCache -or ((Get-Date) - $script:BiosAt).TotalSeconds -gt 120) { $script:BiosCache = @(Get-BiosChecksRaw); $script:BiosAt = Get-Date }
    $script:BiosCache
}

# ---------------------------------------------------------------- Jogos (Steam)
function Get-SteamGames {
    $games = @()
    foreach ($lib in (Get-SteamLibraries)) {
        $dir = Join-Path $lib 'steamapps'
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)) {
            $txt = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
            if ($txt -match '"appid"\s+"(\d+)"') { $id = $Matches[1] } else { continue }
            if ($txt -match '"name"\s+"([^"]+)"') { $name = $Matches[1] } else { continue }
            if ($name -match 'Steamworks|Redistributable|Proton|Steam Linux Runtime') { continue }
            $games += @{ appid = $id; name = $name }
        }
    }
    @($games | Sort-Object { $_.name })
}

function Test-Cs2Running { [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue) }

# ---------------------------------------------------------------- Apps pré-instalados
$script:BloatList = @(
    @{ n = 'Clipchamp.Clipchamp'; t = 'Clipchamp' }, @{ n = 'Microsoft.BingNews'; t = 'Notícias (Bing)' }, @{ n = 'Microsoft.BingWeather'; t = 'Clima (Bing)' }
    @{ n = 'Microsoft.MicrosoftSolitaireCollection'; t = 'Solitaire Collection' }, @{ n = 'Microsoft.GetHelp'; t = 'Obter Ajuda' }, @{ n = 'Microsoft.Getstarted'; t = 'Dicas' }
    @{ n = 'Microsoft.WindowsFeedbackHub'; t = 'Hub de Comentários' }, @{ n = 'Microsoft.ZuneMusic'; t = 'Groove Música / Media Player antigo' }, @{ n = 'Microsoft.ZuneVideo'; t = 'Filmes e TV' }
    @{ n = 'Microsoft.MicrosoftOfficeHub'; t = 'Office (atalho)' }, @{ n = 'Microsoft.People'; t = 'Pessoas' }, @{ n = 'Microsoft.SkypeApp'; t = 'Skype' }
    @{ n = 'Microsoft.Todos'; t = 'Microsoft To Do' }, @{ n = 'Microsoft.PowerAutomateDesktop'; t = 'Power Automate' }, @{ n = 'Microsoft.MixedReality.Portal'; t = 'Portal de Realidade Mista' }
    @{ n = 'Microsoft.549981C3F5F10'; t = 'Cortana' }, @{ n = 'Microsoft.Windows.DevHome'; t = 'Dev Home' }
)
function Get-BloatInstalled {
    $out = @()
    foreach ($b in $script:BloatList) {
        $p = Get-AppxPackage -Name $b.n -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($p) { $out += @{ id = $b.n; name = $b.t } }
    }
    $out
}
function Remove-Bloat([string[]]$Ids) {
    $removed = @()
    foreach ($id in $Ids) {
        if (-not ($script:BloatList | Where-Object { $_.n -eq $id })) { continue }   # só o que está na lista
        Get-AppxPackage -Name $id -ErrorAction SilentlyContinue | Remove-AppxPackage -ErrorAction SilentlyContinue
        $removed += $id
    }
    Write-Log "Apps removidos: $($removed -join ', ')"
    $removed
}

# ---------------------------------------------------------------- Análise do PC
function Get-Analysis {
    $states = Get-TweakStates
    $live = Get-LiveStats; $hw = Get-HardwareInfo
    $startup = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue).Count
    $tempBytes = (Get-DirBytes (Get-CleanTargets | Where-Object { $_.Id -eq 'tempUser' })) + (Get-DirBytes (Get-CleanTargets | Where-Object { $_.Id -eq 'tempWin' }))
    $checks = @(
        @{ id = 'power'; name = 'Plano de energia'; ok = [bool]$states['cs2-power'].on; detail = $(if ($states['cs2-power'].on) { 'Alto desempenho ativo' } else { 'Em modo equilibrado/economia: a CPU demora para acordar' }); action = @{ type = 'tweak'; id = 'cs2-power'; label = 'Ativar' } }
        @{ id = 'dvr'; name = 'Gravação do Xbox em segundo plano'; ok = [bool]$states['perf-gamedvr'].on; detail = $(if ($states['perf-gamedvr'].on) { 'Desligada' } else { 'Ligada: usa GPU e pode causar stutter' }); action = @{ type = 'tweak'; id = 'perf-gamedvr'; label = 'Desligar' } }
        @{ id = 'gamemode'; name = 'Modo de Jogo do Windows'; ok = [bool]$states['perf-gamemode'].on; detail = $(if ($states['perf-gamemode'].on) { 'Ligado' } else { 'Desligado' }); action = @{ type = 'tweak'; id = 'perf-gamemode'; label = 'Ligar' } }
        @{ id = 'disk'; name = 'Espaço livre no disco'; ok = ($live.diskPct -lt 85); detail = "$($live.diskFreeGB) GB livres de $($live.diskTotalGB) GB"; action = @{ type = 'page'; id = 'limpeza'; label = 'Limpar' } }
        @{ id = 'ram'; name = 'Uso de memória'; ok = ($live.ramPct -lt 85); detail = "$($live.ramPct)% em uso ($([math]::Round($live.ramUsedMB/1024,1)) de $([math]::Round($live.ramTotalMB/1024,1)) GB)"; action = @{ type = 'page'; id = 'limpeza'; label = 'Liberar RAM' } }
        @{ id = 'startup'; name = 'Programas na inicialização'; ok = ($startup -le 12); detail = "$startup programas iniciam com o Windows"; action = @{ type = 'util'; id = 'open-startup'; label = 'Revisar' } }
        @{ id = 'temp'; name = 'Arquivos temporários'; ok = ($tempBytes -lt 2GB); detail = ("{0:N1} GB acumulados" -f ($tempBytes / 1GB)); action = @{ type = 'page'; id = 'limpeza'; label = 'Limpar' } }
        @{ id = 'uptime'; name = 'Tempo ligado sem reiniciar'; ok = ($hw.uptimeDays -lt 7); detail = "$($hw.uptimeDays) dias"; action = @{ type = 'none'; id = ''; label = 'Reinicie quando puder' } }
    )
    $score = [int][math]::Round(100 * (@($checks | Where-Object { $_.ok }).Count) / $checks.Count)
    @{ score = $score; checks = $checks; at = (Get-Date).ToString('HH:mm') }
}
