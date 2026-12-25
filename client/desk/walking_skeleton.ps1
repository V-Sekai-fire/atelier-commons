# SPDX-License-Identifier: MIT
# walking_skeleton.ps1 -- the simplest whole thing, from one command, on a Windows desk with WSL: the cluster, the
# authority, a seeded zone and a bot (live_desk_start.sh, in WSL), then two scripted participants in the client.
# The first connects, must see the bot's cube move, grabs a cube and carries it; the second must see the bot's
# cube and the first one's carried cube move.
#
#   client\desk\walking_skeleton.ps1              start what is not running, run the two participants, say the verdict
#   client\desk\walking_skeleton.ps1 -Authority role   the same against the desk whose authority is the role that
#                                                 FoundationDB's server recruits (role_desk_start.sh), on its own ports
#   client\desk\walking_skeleton.ps1 -Check       only say what is there and what is missing; start nothing
#
# It says what is missing and how to get it, and starts nothing that is missing a part. Prints one line a part,
# then WALKING_SKELETON_PASS or WALKING_SKELETON_FAIL. What it needs that is not in the tree: Windows with WSL and
# nix in it; the engine (client/README.md, "The engine"); and, unless nix is to build them, the desk's binaries
# named in ~/.config/atelier-live-desk.env.
param(
	[string]$Engine = $(
		$found = $null
		foreach ($candidate in @("$env:USERPROFILE\Desktop\artemis-test\engine\transparency-capsules-2", "$env:USERPROFILE\Desktop\artemis-test\engine\transparency-capsules",
				"$env:USERPROFILE\Desktop\artemis-test\engine", "$env:LOCALAPPDATA\atelier-client\engine\v0.0.0-20261208040009-1437b1cd6e5a")) {
			if ($null -eq $found -and (Test-Path "$candidate\godot.windows.editor.double.x86_64.console.exe")) { $found = "$candidate\godot.windows.editor.double.x86_64.console.exe" }
		}
		$found),
	[ValidateSet('netphysd', 'role')][string]$Authority = 'netphysd',
	[int]$Port = $(if ($Authority -eq 'role') { 7583 } else { 7483 }),
	[int]$Zone = 7777,
	[switch]$Check
)
$ErrorActionPreference = 'Stop'
$client = Split-Path -Parent $PSScriptRoot
$deskScript = if ($Authority -eq 'role') { 'role_desk' } else { 'live_desk' }
$deskUnits = if ($Authority -eq 'role') { @('atelier-role-desk-fdb', 'atelier-role-desk-bot') } else { @('atelier-live-desk-fdb', 'atelier-live-desk-netphysd', 'atelier-live-desk-bot') }
$deskNames = if ($Authority -eq 'role') { '~/.config/atelier-role-desk.env' } else { '~/.config/atelier-live-desk.env' }
$missing = New-Object System.Collections.Generic.List[string]
function Say([string]$State, [string]$What) { Write-Output ('{0,-8}{1}' -f $State, $What) }

# The engine.
if ($Engine -and (Test-Path $Engine)) { Say 'ok' "engine: $Engine" }
else {
	Say 'MISSING' 'engine: none found'
	$missing.Add("the engine: nix build .#client-engine-windows (in WSL), or the release's four files, into $env:LOCALAPPDATA\atelier-client\engine\v0.0.0-20261208040009-1437b1cd6e5a (client/README.md, The engine)")
}

# WSL, and the desk in it.
$wsl = Get-Command wsl -ErrorAction SilentlyContinue
$deskUp = $false
if ($null -eq $wsl) {
	Say 'MISSING' 'WSL: no wsl command'
	$missing.Add('WSL with a Linux that has systemd user units and nix: the cluster, the authority and the bot run there')
} else {
	$active = (& wsl -e bash -lc "systemctl --user is-active $($deskUnits -join ' ') 2>/dev/null | grep -cx active" | Out-String).Trim()
	$deskUp = $active -eq [string]$deskUnits.Count
	if ($deskUp) { Say 'ok' 'desk: the cluster, the authority and the bot are running' }
	else {
		$start = Join-Path $PSScriptRoot "${deskScript}_start.sh"
		$bytes = [System.IO.File]::ReadAllBytes($start)
		$crlf = [Array]::IndexOf($bytes, [byte]13) -ge 0
		$hasNix = ((& wsl -e bash -lc 'command -v nix >/dev/null && echo yes' | Out-String).Trim() -eq 'yes')
		$hasNames = ((& wsl -e bash -lc "test -f $deskNames && echo yes" | Out-String).Trim() -eq 'yes')
		if ($crlf) {
			Say 'MISSING' "desk: ${deskScript}_start.sh has CR LF line ends here, and bash refuses it"
			$missing.Add('desk scripts with LF line ends: check the tree out again (client/.gitattributes keeps them so), or run from a clone inside WSL')
		} elseif (-not $hasNix -and -not $hasNames) {
			Say 'MISSING' "desk: WSL has no nix, and no $deskNames names built binaries"
			$missing.Add('nix in WSL (it builds fdbserver, fdbcli, seed, netphysd, netphys-loadclient and the guest from the flake: a long build), or their paths in ' + $deskNames)
		} else {
			Say 'stopped' ("desk: not running; " + $(if ($hasNames) { "binaries are named in $deskNames" } else { 'nix will build the binaries from the flake, which is long when its store has none' }))
		}
	}
}

if ($missing.Count -gt 0) {
	Write-Output 'What is missing:'
	foreach ($line in $missing) { Write-Output "  - $line" }
	Write-Output 'WALKING_SKELETON_FAIL parts are missing; nothing was started'
	exit 2
}
if ($Check) { Write-Output 'WALKING_SKELETON_CHECKED nothing is missing; nothing was started'; exit 0 }

if (-not $deskUp) {
	$desk = (& wsl -e wslpath -a ($PSScriptRoot -replace '\\', '/') | Out-String).Trim()
	& wsl -e bash -lc "bash '$desk/${deskScript}_stop.sh' >/dev/null 2>&1; bash '$desk/${deskScript}_start.sh'"
	if ($LASTEXITCODE -ne 0) { Write-Output 'WALKING_SKELETON_FAIL the desk did not start'; exit 1 }
	Say 'started' 'desk: the cluster, the authority and the bot'
}

# A tree that has never been opened has no record of the add-on's classes, and nothing that names one loads.
if (-not (Test-Path (Join-Path $client '.godot\global_script_class_cache.cfg'))) {
	$import = Start-Process -FilePath $Engine -ArgumentList @('--headless', '--path', "`"$client`"", '--import') -Wait -PassThru -WindowStyle Hidden `
		-RedirectStandardOutput (Join-Path $env:TEMP 'walking_skeleton_import.out') -RedirectStandardError (Join-Path $env:TEMP 'walking_skeleton_import.err')
	Say 'ok' 'project: opened once by the engine, so that its classes are known'
}

$server = @("--gw=https://127.0.0.1:$Port/zone", "--disc=http://127.0.0.1:$($Port + 1)/cert-hash", "--zone=$Zone")
function Start-Participant([string]$Name, [string[]]$More) {
	$arguments = @('--headless', '--path', "`"$client`"", '--script', 'res://tests/cube_sandbox/play_through.gd', '--') + $server + $More
	return Start-Process -FilePath $Engine -ArgumentList $arguments -PassThru -WindowStyle Hidden `
		-RedirectStandardOutput (Join-Path $env:TEMP "walking_skeleton_$Name.out") -RedirectStandardError (Join-Path $env:TEMP "walking_skeleton_$Name.err")
}
$first = Start-Participant 'first' @('--player=201', '--watch=101:1', '--watch-seconds=20')
Start-Sleep -Seconds 8
$second = Start-Participant 'second' @('--player=202', '--grab=0', '--watch=101:1,201:1', '--watch-seconds=8')
$first.WaitForExit(120000) | Out-Null
$second.WaitForExit(120000) | Out-Null
$passed = $true
foreach ($name in @('first', 'second')) {
	$line = Get-Content (Join-Path $env:TEMP "walking_skeleton_$name.out") -ErrorAction SilentlyContinue | Where-Object { $_ -match 'PLAY_THROUGH_' } | Select-Object -Last 1
	if ($null -eq $line) { $line = 'no verdict (the client did not run to its end)' }
	Say $(if ($line -match 'PLAY_THROUGH_PASS') { 'ok' } else { 'FAIL' }) "$name participant: $line"
	if ($line -notmatch 'PLAY_THROUGH_PASS') { $passed = $false }
}
if ($passed) { Write-Output 'WALKING_SKELETON_PASS the bot''s cube moves for both, and the second sees the cube the first carries'; exit 0 }
Write-Output 'WALKING_SKELETON_FAIL'
exit 1
