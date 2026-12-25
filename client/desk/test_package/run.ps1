# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# run.ps1 -- starts a small world on this computer, with one scripted visitor in it, and then the client.
# Everything it starts is stopped when the client's window is closed. Nothing is installed.
param([ValidateSet('headset', 'desktop', 'check', 'stop')] [string]$Mode = 'desktop')
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$server = Join-Path $here 'server'
$client = Join-Path $here 'client'
$engine = Join-Path $here 'engine\godot.windows.editor.double.x86_64.exe'
$console = Join-Path $here 'engine\godot.windows.editor.double.x86_64.console.exe'
$state = Join-Path $env:LOCALAPPDATA 'CommonsTest'
$databasePort = 14595; $port = 17483; $hashPort = 17484; $zone = 7777
$avatar = Join-Path $here 'avatar\VRM_mire.vrm'

function Stop-World {
	# Only programs that run from this folder.
	Get-Process fdbserver, netphysd, 'godot.windows.editor.double.x86_64', 'godot.windows.editor.double.x86_64.console' -ErrorAction SilentlyContinue |
		Where-Object { $_.Path -and $_.Path.StartsWith("$here\", [StringComparison]::OrdinalIgnoreCase) } |
		ForEach-Object { try { Stop-Process -Id $_.Id -Force -Confirm:$false; $_.WaitForExit(5000) | Out-Null } catch {} }
}
function Quote([string]$text) { '"' + $text + '"' }
function Start-Hidden([string]$program, [string[]]$arguments, [string]$log, [string]$priority = "Normal") {
	$options = @{ FilePath = $program; WindowStyle = "Hidden"; PassThru = $true; RedirectStandardOutput = "$state\$log.log"; RedirectStandardError = "$state\$log.errors.log" }
	# Windows PowerShell refuses an empty argument list.
	if ($arguments) { $options.ArgumentList = $arguments }
	$process = Start-Process @options
	try { $process.PriorityClass = $priority } catch {}
	$process
}
function Fail([string]$text) { Write-Host ''; Write-Host "It did not start: $text" -ForegroundColor Red; Write-Host "The logs are in $state"; exit 1 }

Stop-World
if ($Mode -eq 'stop') { Write-Host 'Stopped.'; exit 0 }
$world = @("--gw=https://127.0.0.1:$port/zone", "--disc=http://127.0.0.1:$hashPort/cert-hash", "--zone=$zone")
$result = 1
try {
	foreach ($number in $databasePort, $hashPort) {
		if (Get-NetTCPConnection -LocalPort $number -State Listen -ErrorAction SilentlyContinue) { Fail "another program is using port $number." }
	}
	if (Get-NetUDPEndpoint -LocalPort $port -ErrorAction SilentlyContinue) { Fail "another program is using port $port." }
	# Every start is a fresh world; the last run's logs are replaced.
	if (Test-Path $state) { Remove-Item -Recurse -Force -Confirm:$false $state }
	New-Item -ItemType Directory -Force "$state\data", "$state\logs", "$state\certificates" | Out-Null
	$cluster = "$state\world.cluster"
	[IO.File]::WriteAllText($cluster, "test:test@127.0.0.1:$databasePort")

	# On a busy Windows computer the database stops for up to three seconds each time it gathers its five-second
	# statistics, and the world with it. So: no statistics, data in memory, and a higher priority than other programs.
	$quiet = 'system_monitor_interval', 'worker_logging_interval', 'storage_logging_delay', 'sqlite_disk_metric_logging_interval' | ForEach-Object { "--knob_$_=100000" }
	Write-Host 'Starting the database...'
	Start-Hidden "$server\fdbserver.exe" (@('-p', "127.0.0.1:$databasePort", '-C', (Quote $cluster), '-d', (Quote "$state\data"), '-L', (Quote "$state\logs")) + $quiet) 'database' 'High' | Out-Null
	$made = & "$server\fdbcli.exe" -C $cluster --exec 'configure new single memory' --timeout 60
	if ("$made" -notmatch 'Database created') { Fail "the database answered: $made" }

	Write-Host 'Making the world...'
	$env:SEED_ZONES = "$zone"; $env:SEED_PLAYERS = '101,201,202,203,204'
	$seeded = & "$server\seed.exe" $cluster "$server\cube.elf"
	if ("$seeded" -notmatch 'SEED OK') { Fail "the world was not made: $seeded" }

	Write-Host 'Starting the world...'
	$bytes = New-Object byte[] 32
	$random = [Security.Cryptography.RandomNumberGenerator]::Create(); $random.GetBytes($bytes); $random.Dispose()
	[IO.File]::WriteAllText("$state\certificates\ca-seed.b64", [Convert]::ToBase64String($bytes))
	$settings = @{
		NETPHYSD_BIND = '127.0.0.1'; NETPHYSD_CLUSTER_FILE = $cluster; NETPHYSD_ZONE = "$zone"; NETPHYSD_MTLS = '0'
		NETPHYSD_GUEST_SHA = (Get-FileHash -Algorithm SHA256 "$server\cube.elf").Hash.ToLowerInvariant()
		NETPHYSD_CERT_DIR = "$state\certificates"; NETPHYSD_CA_SEED_FILE = "$state\certificates\ca-seed.b64"
		NETPHYSD_PORT = "$port"; NETPHYSD_HASH_PORT = "$hashPort"
		FDB_NETWORK_OPTION_KNOB = 'system_monitor_interval=100000'
	}
	foreach ($name in $settings.Keys) { Set-Item "Env:$name" $settings[$name] }
	$authority = Start-Hidden "$server\netphysd.exe" @() 'world' 'High'
	$up = $false
	foreach ($attempt in 1..120) {
		if ($authority.HasExited) { break }
		try { $answer = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 "http://127.0.0.1:$hashPort/cert-hash"; if ($answer.StatusCode -eq 200) { $up = $true; break } } catch {}
		Start-Sleep -Milliseconds 250
	}
	if (-not $up) { Fail 'the world did not answer.' }

	$project = @('--path', (Quote $client))
	if (-not (Test-Path "$client\.godot\global_script_class_cache.cfg")) {
		Write-Host 'Preparing the client (only the first time)...'
		$import = Start-Hidden $console (@('--headless') + $project + '--import') 'prepare'
		$import.WaitForExit()
	}
	Write-Host 'Calling the visitor...'
	Start-Hidden $console (@('--headless') + $project + '--' + $world + @('--player=101', '--body=1,2,3', '--poses=generator:hands_crossing', '--avatar=none')) 'visitor' | Out-Null
	Start-Sleep -Seconds 4

	if ($Mode -eq 'check') {
		Write-Host 'Checking, about 20 seconds...'
		$check = Start-Hidden $console (@('--headless') + $project + @('--script', 'res://tests/cube_sandbox/play_through.gd', '--') + $world + @('--player=201', '--watch=101:2')) 'check'
		$check.WaitForExit(60000) | Out-Null
		$line = Select-String -Path "$state\check.log" -Pattern 'PLAY_THROUGH' | Select-Object -Last 1
		if ("$line" -match 'PLAY_THROUGH_PASS') { Write-Host 'PASS: the world runs, the visitor moves, and a cube can be picked up and carried.' -ForegroundColor Green; $result = 0 }
		else { Write-Host "FAIL: $line" -ForegroundColor Red; Write-Host "The logs are in $state" }
	} else {
		$arguments = $project + '--' + $world + '--player=201'
		if ($Mode -eq 'headset') { $arguments = @('--xr-mode', 'on') + $project + '--' + $world + @('--player=203', '--poses=openxr', "--avatar=$(if (Test-Path $avatar) { Quote $avatar } else { 'none' })") }
		Write-Host 'Ready. Close the client window to stop everything.' -ForegroundColor Green
		$person = Start-Process -FilePath $engine -ArgumentList $arguments -PassThru -RedirectStandardOutput "$state\client.log" -RedirectStandardError "$state\client.errors.log"
		$person.WaitForExit()
		if ($Mode -eq 'headset' -and (Select-String -Quiet -Path "$state\client.log", "$state\client.errors.log" -Pattern 'OpenXR.*(fail|not |unable|no )')) {
			Write-Host "The headset may not have been found. See $state\client.log" -ForegroundColor Yellow
		}
		$result = 0
	}
} finally { Stop-World }
exit $result
