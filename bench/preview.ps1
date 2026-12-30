# Records the README preview: the real Switch.exe over the sample windows from
# sample-desktop.ps1, captured at its real size with ffmpeg's screen grabber.
param(
    [Parameter(Mandatory)] [string]$Exe,
    [Parameter(Mandatory)] [string]$OutDir
)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\win32.ps1"
New-Item -ItemType Directory -Force $OutDir | Out-Null

$ff = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
if (-not $ff) {
    $zip = Join-Path $env:RUNNER_TEMP "ffmpeg.zip"
    Invoke-WebRequest "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip" -OutFile $zip
    Expand-Archive $zip -DestinationPath "$env:RUNNER_TEMP\ffmpeg" -Force
    $ff = (Get-ChildItem "$env:RUNNER_TEMP\ffmpeg" -Recurse -Filter ffmpeg.exe | Select-Object -First 1).FullName
}

$data = Join-Path $env:RUNNER_TEMP "switch-preview"
New-Item -ItemType Directory -Force "$data\Switch" | Out-Null
Set-Content "$data\Switch\settings.json" '{"auto_update": false, "notify_updates": false, "theme": "dark", "launcher": false}'
$env:APPDATA = $data
& $Exe --quit; Start-Sleep 1
# Run ffmpeg without a console window of its own (it would show up in the switcher).
$hide = @{ WindowStyle = "Hidden" }
$p = Start-Process $Exe -ArgumentList "--background" -PassThru
[void]$p.WaitForInputIdle(10000)
Start-Sleep -Seconds 5
[W]::SetCursorPos(4, 400) | Out-Null

# The build machine's installed apps aren't sample data, so the preview
# leaves launch-from-search off.
# Open once to learn where the panel sits, then close.
Open-Sticky
[void](Wait-Visible)
Start-Sleep -Milliseconds 600
$r = New-Object W+RECT
[void][W]::GetWindowRect((Overlay), [ref]$r)
[W]::Tap($VK_ESC); Wait-Hidden; Start-Sleep -Milliseconds 500
$pad = 12
$x = [math]::Max(0, $r.Left - $pad); $y = [math]::Max(0, $r.Top - $pad)
$w = ($r.Right - $r.Left) + 2 * $pad; $h = ($r.Bottom - $r.Top) + 2 * $pad
$w -= $w % 2; $h -= $h % 2
Write-Host "panel: $($r.Left),$($r.Top) $($r.Right - $r.Left)x$($r.Bottom - $r.Top)"

# Full-screen still for reference.
Open-Sticky; [void](Wait-Visible); Start-Sleep -Milliseconds 700
& $ff -hide_banner -loglevel error -y -f gdigrab -framerate 1 -i desktop -frames:v 1 "$OutDir\screen.png"
[W]::Tap($VK_ESC); Wait-Hidden; Start-Sleep -Milliseconds 500

$rec = Start-Process $ff -ArgumentList "-hide_banner", "-loglevel", "error", "-y", "-f", "gdigrab", "-framerate", "30", "-offset_x", "$x", "-offset_y", "$y", "-video_size", "${w}x${h}", "-draw_mouse", "0", "-i", "desktop", "-t", "11", "-c:v", "libx264", "-preset", "veryfast", "-crf", "16", "-pix_fmt", "yuv420p", "$OutDir\preview.mp4" -PassThru @hide
Start-Sleep -Milliseconds 900
Open-Sticky
Start-Sleep -Milliseconds 900
foreach ($k in 1..4) { [W]::Tap($VK_RIGHT); Start-Sleep -Milliseconds 450 }
Start-Sleep -Milliseconds 300
Type-Text "note"
Start-Sleep -Milliseconds 1100
foreach ($k in 1..4) { [W]::Tap($VK_BACK); Start-Sleep -Milliseconds 120 }
Start-Sleep -Milliseconds 500
foreach ($k in 1..2) { [W]::Tap($VK_LEFT); Start-Sleep -Milliseconds 450 }
Start-Sleep -Milliseconds 700
[W]::Tap($VK_ESC)
$rec | Wait-Process -Timeout 30
& $Exe --quit

# A GIF for the README (GitHub plays GIFs inline), at full size.
& $ff -hide_banner -loglevel error -y -i "$OutDir\preview.mp4" -vf "fps=20,split[a][b];[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle" "$OutDir\preview.gif"
Get-ChildItem $OutDir | Format-Table Name, Length | Out-String | Write-Host

# Artifact downloads aren't always reachable from where this is reviewed, so
# also print the media into the log as base64.
foreach ($f in "preview.mp4", "screen.png") {
    $path = Join-Path $OutDir $f
    if (-not (Test-Path $path)) { continue }
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($path))
    Write-Host "=====BEGIN $f====="
    for ($i = 0; $i -lt $b64.Length; $i += 4000) { Write-Host $b64.Substring($i, [math]::Min(4000, $b64.Length - $i)) }
    Write-Host "=====END $f====="
}
