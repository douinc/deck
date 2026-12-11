# Renders each panel of index.html to out/NN-name.png (1080 x 1920, 9:16) for Google Play.
# Requires Google Chrome.
# Chrome logs harmless warnings to stderr, so don't stop on them
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Drawing
Set-Location $PSScriptRoot
$chrome = if ($env:CHROME) { $env:CHROME } else { "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" }
$names = 'hero', 'pointer', 'thumb', 'timer', 'arrange', 'offline'
$profile = Join-Path ([IO.Path]::GetTempPath()) "deck-play-render"
New-Item -ItemType Directory -Force out | Out-Null
$page = (Resolve-Path index.html).Path -replace '\\', '/'
for ($i = 0; $i -lt $names.Count; $i++) {
  $n = $i + 1
  $file = Join-Path (Resolve-Path out) ('{0:D2}-{1}.png' -f $n, $names[$i])
  & $chrome --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 `
    --user-data-dir="$profile" --allow-file-access-from-files `
    --window-size=1320,2347 --virtual-time-budget=3000 `
    --screenshot="$file" "file:///$page`?p=$n" 2>$null | Out-Null
  # Play wants exactly 9:16: scale the 1320 x 2347 render to 1080 x 1920
  $src = [System.Drawing.Image]::FromFile($file)
  $dst = New-Object System.Drawing.Bitmap 1080, 1920
  $g = [System.Drawing.Graphics]::FromImage($dst)
  $g.InterpolationMode = 'HighQualityBicubic'
  $g.DrawImage($src, 0, 0, 1080, 1920)
  $src.Dispose(); $g.Dispose()
  $dst.Save($file, [System.Drawing.Imaging.ImageFormat]::Png); $dst.Dispose()
  Write-Host "  $file"
}
