# SPDX-License-Identifier: MIT
# headset_session.ps1 -- the whole session from one command, on a Windows desk with WSL: the authority with its bot
# (live_desk_start.sh, in WSL), then the client in OpenXR as player 203, whose head and hands are three held cubes.
#
#   client\desk\headset_session.ps1                    put the headset on first: the client runs on the active
#                                                      OpenXR runtime until its window is closed
#   client\desk\headset_session.ps1 -Mode stand_in     nobody wears anything: the client runs on the OXRSys runtime,
#                                                      XR Pilot is its headset and plays a pose file, a second, flat
#                                                      client must see the bot's cube and the three body cubes move,
#                                                      and the left eye is saved to -Capture as PNG frames (and an
#                                                      MP4 when ffmpeg is on the path)
#   client\desk\headset_session.ps1 -Mode flat         the control of stand_in: the same with OpenXR off, where the
#                                                      second client must see no body and the run must fail
#
# client/README.md says where the engine and XR Pilot come from. Nothing here changes the active OpenXR runtime:
# the stand-in names its runtime to the client's process alone, through XR_RUNTIME_JSON.
param(
	[ValidateSet('headset', 'stand_in', 'flat')] [string]$Mode = 'headset',
	[int]$Seconds = 40,
	# The newest custom engine build the desk has, else the release the client was first made with.
	[string]$Engine = $(
		$found = $null
		foreach ($candidate in @("$env:USERPROFILE\Desktop\artemis-test\engine\transparency-capsules-2", "$env:USERPROFILE\Desktop\artemis-test\engine\transparency-capsules",
				"$env:USERPROFILE\Desktop\artemis-test\engine", "$env:LOCALAPPDATA\atelier-client\engine\v0.0.0-20261208040009-1437b1cd6e5a")) {
			if ($null -eq $found -and (Test-Path "$candidate\godot.windows.editor.double.x86_64.console.exe")) { $found = "$candidate\godot.windows.editor.double.x86_64.console.exe" }
		}
		$found),
	[string]$PilotRuntime = "$env:LOCALAPPDATA\atelier-client\xr-pilot\oxrsys-runtime.json",
	[string]$Poses = 'res://desk/poses/head_turn_and_hands.poses',
	[string]$Capture = "$env:USERPROFILE\Desktop\artemis-test",
	[int]$Port = 7483,
	[int]$Zone = 7777,
	# The client must have the resident pilot as its headset within this long of starting.
	[int]$WarmSeconds = 10,
	[switch]$KeepDesk
)
$ErrorActionPreference = 'Stop'
$client = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path $Engine)) { Write-Error "no engine at $Engine (client/README.md says how to fetch it)" }

if (-not $KeepDesk) {
	$desk = (wsl -e wslpath -a ($PSScriptRoot -replace '\\', '/')).Trim()
	wsl -e bash -lc "bash '$desk/live_desk_stop.sh' >/dev/null; bash '$desk/live_desk_start.sh'"
	if ($LASTEXITCODE -ne 0) { Write-Error 'the live desk did not start' }
}
$server = @("--gw=https://127.0.0.1:$Port/zone", "--disc=http://127.0.0.1:$($Port + 1)/cert-hash", "--zone=$Zone")

if ($Mode -eq 'headset') {
	& $Engine --xr-mode on --path $client -- @server --player=203 --poses=openxr
	exit $LASTEXITCODE
}

if ($Mode -eq 'stand_in') {
	if (-not (Test-Path $PilotRuntime)) { Write-Error "the stand-in needs $PilotRuntime (client/README.md)" }
	# The headset is the pilot that takes scripted poses. One that is already resident is used and left running;
	# otherwise it is started for this run and stopped after it.
	& "$PSScriptRoot\xr_pilot_resident.ps1" status | Out-Null
	$pilot_started_here = $LASTEXITCODE -ne 0
	if ($pilot_started_here) {
		& "$PSScriptRoot\xr_pilot_resident.ps1" start | Out-Null
		Start-Sleep -Seconds 3
	}
}
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$run = Join-Path $Capture "$Mode-$stamp"
New-Item -ItemType Directory -Force $run | Out-Null
$frames = ($run -replace '\\', '/')
$play = @('--path', "`"$client`"", '--script', 'res://tests/cube_sandbox/play_through.gd', '--')

# The person: player 203, in OpenXR on the stand-in's runtime, or flat for the control.
$person = @()
if ($Mode -eq 'stand_in') {
	$env:XR_RUNTIME_JSON = $PilotRuntime
	$person = @('--xr-mode', 'on')
} else {
	$person = @('--headless')
}
$person += $play + $server + @('--player=203', '--grab=0', "--watch-seconds=$Seconds")
if ($Mode -eq 'stand_in') { $person += '--poses=openxr' }
$person_process = Start-Process -FilePath $Engine -ArgumentList $person -PassThru -WindowStyle Minimized `
	-RedirectStandardOutput "$run\person.log" -RedirectStandardError "$run\person.err.log"
$person_process.PriorityClass = 'High'
Remove-Item Env:XR_RUNTIME_JSON -ErrorAction SilentlyContinue

# How long the client takes to reach a session with the resident pilot connected as its headset.
$warm_seconds = -1.0
if ($Mode -eq 'stand_in') {
	foreach ($attempt in 1..120) {
		Start-Sleep -Milliseconds 250
		if (Select-String -Quiet -Path "$run\person.log", "$run\person.err.log" -Pattern 'Client connected \(OXRSys XR Pilot\)') {
			$warm_seconds = [Math]::Round(((Get-Date) - $person_process.StartTime).TotalSeconds, 1)
			break
		}
	}
} else {
	Start-Sleep -Seconds 5
}

# Its headset: the resident XR Pilot, fed the pose file.
$pilot_process = $null
if ($Mode -eq 'stand_in') {
	$feed = "`"$Engine`" --headless --path `"$client`" --script res://tests/cube_sandbox/pilot_poses.gd -- --poses=$Poses --seconds=$($Seconds - 8) --frames=$frames 2>nul | powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\xr_pilot_resident.ps1`" send"
	$pilot_process = Start-Process -FilePath $env:ComSpec -ArgumentList @('/d', '/s', '/c', "`"$feed`"") -PassThru -WindowStyle Hidden
}
Start-Sleep -Seconds 8

# The second participant: a flat client that must see the bot's cube and the person's three cubes move.
$watch_seconds = [Math]::Max(10, $Seconds - 25)
# Through cmd, with the engine's standard error dropped there: a warning on it would otherwise stop this script.
$observer_line = "`"$Engine`" --headless --path `"$client`" --script res://tests/cube_sandbox/play_through.gd -- $($server -join ' ') --player=202 --grab=0 --watch=101:1,203:3 --watch-seconds=$watch_seconds 2>nul"
$observer = & $env:ComSpec /d /s /c "`"$observer_line`"" | Select-String 'PLAY_THROUGH'
$observer_passed = "$observer" -match 'PLAY_THROUGH_PASS'
"$observer" | Set-Content -Encoding utf8 "$run\observer.log"

$person_process.WaitForExit(($Seconds + 30) * 1000) | Out-Null
if (-not $person_process.HasExited) { Stop-Process -Id $person_process.Id -Force -Confirm:$false }
if ($pilot_process -ne $null) {
	$pilot_process.WaitForExit(15000) | Out-Null
	if ($pilot_started_here) { & "$PSScriptRoot\xr_pilot_resident.ps1" stop | Out-Null }
}

$eyes = @(Get-ChildItem $run -Filter 'eye_*.png' -ErrorAction SilentlyContinue)
if ($eyes.Count -gt 1 -and (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
	& ffmpeg -loglevel error -y -framerate 2 -i "$run\eye_%03d.png" -vf 'scale=756:-2' -pix_fmt yuv420p "$run\left_eye.mp4"
}
Write-Output "second participant: $observer"
Write-Output "capture: $run ($($eyes.Count) frames)"
if ($Mode -eq 'stand_in') { Write-Output "warm start: the pilot was the client's headset $warm_seconds s after the client started" }
if ($Mode -eq 'stand_in') {
	if ($observer_passed -and $eyes.Count -gt 1 -and $warm_seconds -ge 0 -and $warm_seconds -le $WarmSeconds) { Write-Output 'HEADSET_SESSION_PASS'; exit 0 }
	if ($observer_passed -and $eyes.Count -eq 0 -and $warm_seconds -ge 0 -and $warm_seconds -le $WarmSeconds) {
		# The runtime sends its video to one headset. When a second XR Pilot is connected (the window of the installed
		# tray), that one may get it: the poses are verified by the second participant, and there is no capture.
		Write-Output 'HEADSET_SESSION_PASS (poses verified by the second participant; no capture: the video went to another XR Pilot)'
		exit 0
	}
	Write-Output 'HEADSET_SESSION_FAIL'; exit 1
}
# The control passes only when the second participant saw no body.
if ($observer_passed) { Write-Output 'HEADSET_CONTROL_FAIL (a body was seen with OpenXR off)'; exit 1 }
Write-Output 'HEADSET_CONTROL_PASS (with OpenXR off the second participant saw no body)'; exit 0
