# Measures one Switch.exe build: start-up time, idle memory and CPU, the cost
# of opening the switcher, and frame timing (the exe must be built with
# `--features perf` for the frame numbers). Writes a JSON summary to -Out.
param(
    [Parameter(Mandatory)] [string]$Exe,
    [Parameter(Mandatory)] [string]$Out,
    [int]$StartRuns = 12,
    [int]$Cycles = 30,
    [int]$TrimWaitSec = 65
)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\win32.ps1"

# A clean settings folder; only the update check is turned off so it can't
# add network work to the measurements.
$data = Join-Path $env:RUNNER_TEMP ("switch-bench-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force "$data\Switch" | Out-Null
Set-Content "$data\Switch\settings.json" '{"auto_update": false, "notify_updates": false}'
$env:APPDATA = $data
$env:SWITCH_PERF_FILE = "$data\perf.csv"

function Quit-Switch {
    & $Exe --quit
    Start-Sleep -Milliseconds 300
    Get-Process Switch -ErrorAction SilentlyContinue | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue
    Get-Process Switch -ErrorAction SilentlyContinue | Stop-Process -Force
}
function Median($xs) { $s = @($xs | Sort-Object); if ($s.Count -eq 0) { return 0 }; $s[[int][math]::Floor(($s.Count - 1) / 2)] }

Quit-Switch

# ---- Start-up: launch until the message loop is idle (windows, graphics and
# keyboard hook are all set up by then). The first run warms the disk cache.
$starts = @()
for ($i = 0; $i -lt $StartRuns; $i++) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process $Exe -ArgumentList "--background" -PassThru
    [void]$p.WaitForInputIdle(10000)
    $t = $sw.Elapsed.TotalMilliseconds
    if ($i -gt 0) { $starts += $t }
    Start-Sleep -Milliseconds 400
    Quit-Switch
}

# ---- Idle
$p = Start-Process $Exe -ArgumentList "--background" -PassThru
[void]$p.WaitForInputIdle(10000)
Start-Sleep -Seconds 1
$p.Refresh(); $ws_start = $p.WorkingSet64; $priv_start = $p.PrivateMemorySize64
Start-Sleep -Seconds 9          # past the icon warm-up at 3 s
$p.Refresh(); $ws_idle = $p.WorkingSet64; $priv_idle = $p.PrivateMemorySize64
$cpu0 = $p.TotalProcessorTime.TotalMilliseconds; $cyc0 = [W]::Mcycles($p.Handle)
Start-Sleep -Seconds 30
$p.Refresh(); $idle_cpu = $p.TotalProcessorTime.TotalMilliseconds - $cpu0; $idle_cyc = [W]::Mcycles($p.Handle) - $cyc0
$handles_idle = $p.HandleCount

# ---- Switching between other apps while Switch sits in the tray
$targets = @(Get-Process | Where-Object { $_.MainWindowTitle -and $_.ProcessName -ne "Switch" } | ForEach-Object { $_.MainWindowHandle })
$cyc0 = [W]::Mcycles($p.Handle)
for ($i = 0; $i -lt 120; $i++) { [W]::Focus($targets[$i % $targets.Count]); Start-Sleep -Milliseconds 40 }
Start-Sleep -Milliseconds 500
$focus_cyc = [W]::Mcycles($p.Handle) - $cyc0

# Typing in another app (the desktop here, so no sample window changes):
# every keystroke passes through Switch's keyboard hook.
[W]::Focus([W]::FindWindow("Progman", "Program Manager"))
Start-Sleep -Milliseconds 300
$cyc0 = [W]::Mcycles($p.Handle)
for ($i = 0; $i -lt 300; $i++) { [W]::Tap([uint16](0x41 + ($i % 26))); Start-Sleep -Milliseconds 5 }
Start-Sleep -Milliseconds 300
$typing_cyc = [W]::Mcycles($p.Handle) - $cyc0

# Long idle: memory once start-up work has settled (75 s after launch).
Start-Sleep -Seconds 20
$p.Refresh(); $ws_idle_long = $p.WorkingSet64

# ---- Open / navigate / close cycles
$lat = @()
$p.Refresh(); $cpu0 = $p.TotalProcessorTime.TotalMilliseconds; $cyc0 = [W]::Mcycles($p.Handle)
[W]::SetCursorPos(4, 400) | Out-Null
for ($i = 0; $i -lt $Cycles; $i++) {
    Open-Sticky
    $l = Wait-Visible
    if ($l -ge 0) { $lat += $l }
    Start-Sleep -Milliseconds 260
    for ($k = 0; $k -lt 4; $k++) { [W]::Tap($VK_RIGHT); Start-Sleep -Milliseconds 110 }
    if ($i % 5 -eq 0) { Type-Text "no"; Start-Sleep -Milliseconds 150; [W]::Tap($VK_BACK); [W]::Tap($VK_BACK); Start-Sleep -Milliseconds 150 }
    [W]::Tap($VK_ESC)
    Wait-Hidden
    Start-Sleep -Milliseconds 250
}
$p.Refresh()
$cycle_cpu = ($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / [math]::Max(1, $Cycles)
$cycle_cyc = ([W]::Mcycles($p.Handle) - $cyc0) / [math]::Max(1, $Cycles)
$ws_after = $p.WorkingSet64; $priv_after = $p.PrivateMemorySize64; $ws_peak = $p.PeakWorkingSet64
$handles_after = $p.HandleCount
Start-Sleep -Seconds $TrimWaitSec
$p.Refresh(); $ws_trim = $p.WorkingSet64
Quit-Switch

# ---- Frame timing (perf builds only)
$frames = @()
if (Test-Path $env:SWITCH_PERF_FILE) {
    $frames = @(Get-Content $env:SWITCH_PERF_FILE | Where-Object { $_ } | ForEach-Object {
        $c = $_.Split(','); [pscustomobject]@{ frames = [int]$c[0]; r_avg = [double]$c[1]; r_p95 = [double]$c[2]; r_max = [double]$c[3]; i_avg = [double]$c[4]; i_p95 = [double]$c[5]; i_max = [double]$c[6]; t_avg = [double]$c[7] }
    })
}
function Col($n) { @($frames | ForEach-Object { $_.$n }) }

$res = [ordered]@{
    exe_kb             = [math]::Round((Get-Item $Exe).Length / 1KB, 1)
    windows            = @(Get-Process | Where-Object { $_.MainWindowTitle }).Count
    startup_ms_median  = [math]::Round((Median $starts), 1)
    startup_ms_all     = @($starts | ForEach-Object { [math]::Round($_, 1) })
    ws_start_mb        = [math]::Round($ws_start / 1MB, 2)
    ws_idle_mb         = [math]::Round($ws_idle / 1MB, 2)
    private_idle_mb    = [math]::Round($priv_idle / 1MB, 2)
    idle_cpu_ms_30s    = [math]::Round($idle_cpu, 1)
    idle_mcycles_30s   = [math]::Round($idle_cyc, 2)
    focus_mcycles_120  = [math]::Round($focus_cyc, 2)
    typing_mcycles_300 = [math]::Round($typing_cyc, 2)
    ws_idle_75s_mb     = [math]::Round($ws_idle_long / 1MB, 2)
    handles_idle       = $handles_idle
    open_ms_median     = [math]::Round((Median $lat), 2)
    open_ms_all        = @($lat | ForEach-Object { [math]::Round($_, 1) })
    cpu_ms_per_session = [math]::Round($cycle_cpu, 1)
    mcycles_per_session = [math]::Round($cycle_cyc, 2)
    ws_after_mb        = [math]::Round($ws_after / 1MB, 2)
    private_after_mb   = [math]::Round($priv_after / 1MB, 2)
    ws_peak_mb         = [math]::Round($ws_peak / 1MB, 2)
    ws_after_trim_mb   = [math]::Round($ws_trim / 1MB, 2)
    handles_after      = $handles_after
    sessions_timed     = $frames.Count
    frames_per_session = Median (Col frames)
    render_us_avg      = Median (Col r_avg)
    render_us_p95      = Median (Col r_p95)
    render_us_max      = Median (Col r_max)
    frame_ms_avg       = Median (Col i_avg)
    frame_ms_p95       = Median (Col i_p95)
    frame_ms_max       = Median (Col i_max)
    thumbs_us_avg      = Median (Col t_avg)
}
$res | ConvertTo-Json | Set-Content $Out
$res | ConvertTo-Json | Write-Host
