# Opens a set of ordinary windows with made-up sample content, so the
# benchmark and the README preview have something realistic to switch between.
# Everything here is sample data; nothing comes from a real PC or account.
param([string]$Root = "C:\SwitchSample")

$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force -Path $Root, "$Root\pages", "$Root\Photos", "$Root\Projects", "$Root\edge" | Out-Null

# Dark desktop, dark apps, plain background.
$pers = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
New-Item -Force -Path $pers | Out-Null
Set-ItemProperty $pers AppsUseLightTheme 0 -Type DWord
Set-ItemProperty $pers SystemUsesLightTheme 0 -Type DWord
. "$PSScriptRoot\win32.ps1"
[W]::SystemParametersInfo(0x0014, 0, "", 3) | Out-Null       # no wallpaper
[W]::SetSysColors(1, @(1), @(0x2a1f1b)) | Out-Null          # desktop color (BGR)

try { Set-DisplayResolution -Width 1920 -Height 1080 -Force -ErrorAction Stop } catch { Write-Host "resolution: $_" }

Set-Content "$Root\Grocery list.txt" "Milk`r`nEggs`r`nCoffee beans`r`nSpinach`r`nTortillas`r`nLemons`r`nOlive oil`r`nBread"
Set-Content "$Root\Meeting notes.txt" "Weekly sync`r`n- Ship the beta on Friday`r`n- Review the new icons`r`n- Plan the next sprint`r`n`r`nAction items`r`n- Write release notes`r`n- Book the demo room"
Set-Content "$Root\Packing list.txt" "Weekend trip`r`n[ ] Charger`r`n[ ] Headphones`r`n[ ] Rain jacket`r`n[ ] Book`r`n[ ] Snacks"
foreach ($n in "Beach.jpg", "Mountains.jpg", "City.jpg", "Garden.jpg") { Set-Content "$Root\Photos\$n" "" }
foreach ($n in "Website", "Budget", "Garden plan", "Recipes") { New-Item -ItemType Directory -Force "$Root\Projects\$n" | Out-Null }

$css = "body{margin:0;font-family:Segoe UI,sans-serif;background:BG;color:#fff}header{padding:28px 36px;font-size:30px;font-weight:600}main{display:grid;grid-template-columns:repeat(3,1fr);gap:18px;padding:0 36px}div{border-radius:14px;padding:22px;background:rgba(255,255,255,.14);font-size:19px;min-height:120px}b{display:block;font-size:40px;margin-top:10px}"
$pages = @(
    @{ f = "weather"; t = "Weather"; bg = "linear-gradient(160deg,#2b6cb0,#63b3ed)"; cards = @("Mon<b>72&deg;</b>", "Tue<b>68&deg;</b>", "Wed<b>75&deg;</b>", "Thu<b>70&deg;</b>", "Fri<b>66&deg;</b>", "Sat<b>74&deg;</b>") },
    @{ f = "recipes"; t = "Recipes - Weeknight dinners"; bg = "linear-gradient(160deg,#c05621,#f6ad55)"; cards = @("Lemon pasta<b>25 min</b>", "Veggie tacos<b>30 min</b>", "Tomato soup<b>40 min</b>", "Fried rice<b>20 min</b>", "Chili<b>50 min</b>", "Pesto bowls<b>15 min</b>") },
    @{ f = "calendar"; t = "Calendar - December"; bg = "linear-gradient(160deg,#553c9a,#9f7aea)"; cards = @("Standup<b>9:30</b>", "Design review<b>11:00</b>", "Lunch<b>12:30</b>", "Focus time<b>2:00</b>", "1:1<b>3:30</b>", "Gym<b>6:00</b>") },
    @{ f = "music"; t = "Music - Now playing"; bg = "linear-gradient(160deg,#276749,#68d391)"; cards = @("Track 1<b>3:41</b>", "Track 2<b>4:02</b>", "Track 3<b>2:58</b>", "Track 4<b>3:15</b>", "Track 5<b>5:20</b>", "Track 6<b>3:33</b>") }
)
foreach ($p in $pages) {
    $cards = ($p.cards | ForEach-Object { "<div>$_</div>" }) -join ""
    Set-Content "$Root\pages\$($p.f).html" "<!doctype html><html><head><title>$($p.t)</title><style>$($css.Replace('BG', $p.bg))</style></head><body><header>$($p.t)</header><main>$cards</main></body></html>"
}

$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (-not (Test-Path $edge)) { $edge = "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" }
$i = 0
foreach ($p in $pages) {
    if (Test-Path $edge) {
        $x = 80 + 60 * $i; $y = 60 + 40 * $i
        Start-Process $edge -ArgumentList "--user-data-dir=$Root\edge", "--no-first-run", "--no-default-browser-check", "--disable-sync", "--window-size=1100,720", "--window-position=$x,$y", "--app=file:///$($Root.Replace('\','/'))/pages/$($p.f).html"
        Start-Sleep -Seconds 2
    }
    $i++
}
foreach ($f in "Grocery list.txt", "Meeting notes.txt", "Packing list.txt") {
    Start-Process notepad.exe -ArgumentList "`"$Root\$f`""
    Start-Sleep -Milliseconds 700
}
Start-Process explorer.exe -ArgumentList "`"$Root\Photos`""
Start-Sleep -Seconds 1
Start-Process explorer.exe -ArgumentList "`"$Root\Projects`""
Start-Sleep -Seconds 1
Start-Process powershell.exe -ArgumentList "-NoExit", "-Command", "`$host.UI.RawUI.WindowTitle='Build'; Write-Host 'Building project...'; 1..12 | % { Write-Host ('  step ' + `$_ + ' ok') }"
Start-Sleep -Seconds 1
Start-Process charmap.exe
Start-Sleep -Seconds 3

# Hide every other window the build machine has open (its own consoles and
# dialogs), so only the sample windows above show up.
$keep = @("Weather", "Recipes - Weeknight dinners", "Calendar - December", "Music - Now playing",
    "Grocery list.txt - Notepad", "Meeting notes.txt - Notepad", "Packing list.txt - Notepad",
    "Photos - File Explorer", "Projects - File Explorer", "Build", "Character Map")
$shell = @("Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd")
$sample = @()
foreach ($w in [W]::Windows()) {
    $h, $cls, $title = $w -split "\|", 3
    if ($shell -contains $cls) { continue }
    if ($keep -contains $title) { $sample += [IntPtr][long]$h; continue }
    Write-Host "hiding: $cls"
    [void][W]::ShowWindow([IntPtr][long]$h, 0)
}
# Bring each sample window forward once so every one has painted (and the
# most recently used order looks natural).
foreach ($h in $sample) { [W]::Focus($h); Start-Sleep -Milliseconds 350 }
Write-Host "Sample windows: $($sample.Count)"
[W]::Windows() | ForEach-Object { ($_ -split "\|", 3)[2] } | Write-Host
