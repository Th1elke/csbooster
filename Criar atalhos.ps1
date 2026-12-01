# Cria os atalhos do CS2 Booster:
#   - Área de Trabalho: "CS2 Booster" (tecla de atalho Ctrl+Alt+B)
#   - Menu Iniciar:     "CS2 Booster" (aparece ao pesquisar no Windows)
# Se você mudar a pasta do booster de lugar, rode este script de novo
# (botão direito > Executar com o PowerShell).

$Root   = $PSScriptRoot
$Script = Join-Path $Root 'launcher.ps1'
$Icon   = Join-Path $Root 'CS2Booster.ico'

# ---------------------------------------------------------------- Ícone (gerado uma vez)
if (-not (Test-Path -LiteralPath $Icon)) {
    Add-Type -AssemblyName System.Drawing
    $sizes = 256, 48, 32, 16
    $pngs  = New-Object 'System.Collections.Generic.List[byte[]]'
    foreach ($s in $sizes) {
        $bmp = New-Object Drawing.Bitmap $s, $s
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode     = 'AntiAlias'
        $g.TextRenderingHint = 'AntiAliasGridFit'
        $r = [single]($s * 0.22); $d = $r * 2; $m = [single]($s - 1)
        $path = New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, $d, $d, 180, 90)
        $path.AddArc($m - $d, 0, $d, $d, 270, 90)
        $path.AddArc($m - $d, $m - $d, $d, $d, 0, 90)
        $path.AddArc(0, $m - $d, $d, $d, 90, 90)
        $path.CloseFigure()
        $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(245, 166, 35))), $path)
        $font = New-Object Drawing.Font('Segoe UI Black', [single]($s * 0.40), [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
        $fmt  = New-Object Drawing.StringFormat
        $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
        $g.DrawString('CS', $font, (New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(17, 19, 24))), (New-Object Drawing.RectangleF 0, ([single]($s * 0.03)), $s, $s), $fmt)
        $g.Dispose()
        $ms = New-Object IO.MemoryStream
        $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
        $pngs.Add($ms.ToArray())
        $bmp.Dispose()
    }
    # Arquivo .ico com as imagens PNG dentro
    $out = New-Object IO.MemoryStream
    $bw  = New-Object IO.BinaryWriter $out
    $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $bw.Write([byte]($sizes[$i] % 256)); $bw.Write([byte]($sizes[$i] % 256))
        $bw.Write([byte]0); $bw.Write([byte]0)
        $bw.Write([uint16]1); $bw.Write([uint16]32)
        $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
        $offset += $pngs[$i].Length
    }
    foreach ($p in $pngs) { $bw.Write($p) }
    $bw.Flush()
    [IO.File]::WriteAllBytes($Icon, $out.ToArray())
}

# ---------------------------------------------------------------- Atalhos
$shell = New-Object -ComObject WScript.Shell
function New-BoosterShortcut([string]$LinkPath, [string]$Hotkey) {
    $lnk = $shell.CreateShortcut($LinkPath)
    $lnk.TargetPath       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $lnk.Arguments        = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Script`""
    $lnk.WorkingDirectory = $Root
    $lnk.IconLocation     = "$Icon,0"
    $lnk.WindowStyle      = 7   # minimizado, para não piscar janela
    $lnk.Description      = 'CS2 Booster'
    if ($Hotkey) { $lnk.Hotkey = $Hotkey }
    $lnk.Save()
    $LinkPath
}

$desktopLink = New-BoosterShortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'CS2 Booster.lnk') 'CTRL+ALT+B'
$startLink   = New-BoosterShortcut (Join-Path ([Environment]::GetFolderPath('Programs')) 'CS2 Booster.lnk') $null

Write-Host "Atalho criado: $desktopLink  (Ctrl+Alt+B)"
Write-Host "Atalho criado: $startLink"
