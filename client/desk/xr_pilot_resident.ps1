# SPDX-License-Identifier: MIT
# xr_pilot_resident.ps1 -- an XR Pilot that takes scripted poses: one `xr-pilot --agent` of the installed XR Pilot,
# restarted if it exits, with its window parked off the screen, taking its line protocol from the named pipe
# \\.\pipe\atelier-xr-pilot. XR Pilot is the headset of the OXRSys OpenXR runtime; a client whose own process has
# XR_RUNTIME_JSON set to OXRSys finds the resident pilot connected within seconds, with no pilot to start.
#
#   xr_pilot_resident.ps1 start        start the supervisor (does nothing when it already runs)
#   xr_pilot_resident.ps1 status       RESIDENT with the process ids, or NOT RESIDENT (exit 1)
#   xr_pilot_resident.ps1 stop         stop the supervisor and its pilot, and nothing else
#                                      (a pilot started from the tray is another process: never stopped here)
#   ... | xr_pilot_resident.ps1 send   pass lines of the pilot's protocol from standard input to the pilot
#   xr_pilot_resident.ps1 register     start it at this user's logon: one file in the user's Startup folder
#   xr_pilot_resident.ps1 unregister   remove that file
#
# The log, the pilot's replies and the process ids are under %LOCALAPPDATA%\atelier-client\xr-pilot\.
param(
	[Parameter(Position = 0)] [ValidateSet('start', 'status', 'stop', 'send', 'register', 'unregister', 'supervise')]
	[string]$Command = 'status',
	# The installed XR Pilot. A desk without one can name an unpacked copy.
	[string]$Pilot = "$env:LOCALAPPDATA\Programs\XR Pilot\bin\xr-pilot.exe",
	[string]$State = "$env:LOCALAPPDATA\atelier-client\xr-pilot"
)
$ErrorActionPreference = 'Stop'
$pipe_name = 'atelier-xr-pilot'
$ids_file = Join-Path $State 'resident.ids'
$log_file = Join-Path $State 'resident.log'
$replies_file = Join-Path $State 'resident.replies.log'
$startup_file = Join-Path ([Environment]::GetFolderPath('Startup')) 'atelier-xr-pilot-resident.cmd'

function Write-Log([string]$text) {
	Add-Content -Encoding utf8 -Path $log_file -Value ("{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text)
}

# The supervisor's and the pilot's process ids, or $null when the supervisor is not alive.
function Get-Resident {
	if (-not (Test-Path $ids_file)) { return $null }
	$ids = @(Get-Content $ids_file)
	$supervisor = Get-Process -Id ([int]$ids[0]) -ErrorAction SilentlyContinue
	if ($null -eq $supervisor -or $supervisor.ProcessName -notmatch 'powershell') { return $null }
	return $ids
}

function Stop-Tree([int]$id) {
	foreach ($child in @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$id")) { Stop-Tree $child.ProcessId }
	Stop-Process -Id $id -Force -Confirm:$false -ErrorAction SilentlyContinue
}

switch ($Command) {
	'status' {
		$ids = Get-Resident
		if ($null -eq $ids) { Write-Output 'NOT RESIDENT'; exit 1 }
		Write-Output "RESIDENT supervisor=$($ids[0]) shell=$($ids[1]) pipe=\\.\pipe\$pipe_name log=$log_file"
		# Other pilots on the desk (an installed tray and its window) are reported and never touched.
		$own = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($ids[1]) AND Name='xr-pilot.exe'" | ForEach-Object { $_.ProcessId })
		foreach ($other in @(Get-Process -Name 'xr-pilot' -ErrorAction SilentlyContinue | Where-Object { $own -notcontains $_.Id })) {
			Write-Output "another XR Pilot runs beside it: process $($other.Id), started $($other.StartTime.ToString('HH:mm:ss'))"
		}
		exit 0
	}
	'start' {
		if ($null -ne (Get-Resident)) { Write-Output 'already resident'; exit 0 }
		if (-not (Test-Path $Pilot)) { Write-Error "no XR Pilot at $Pilot (client/README.md says how to unpack it)" }
		New-Item -ItemType Directory -Force $State | Out-Null
		Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy',
			'Bypass', '-File', "`"$PSCommandPath`"", 'supervise', '-Pilot', "`"$Pilot`"", '-State', "`"$State`"") | Out-Null
		foreach ($attempt in 1..40) {
			Start-Sleep -Milliseconds 250
			if ($null -ne (Get-Resident)) { Write-Output 'resident'; exit 0 }
		}
		Write-Error "the supervisor did not start; see $log_file"
	}
	'stop' {
		$ids = Get-Resident
		if ($null -eq $ids) { Write-Output 'was not resident'; Remove-Item $ids_file -ErrorAction SilentlyContinue; exit 0 }
		Stop-Process -Id ([int]$ids[0]) -Force -Confirm:$false -ErrorAction SilentlyContinue
		Stop-Tree ([int]$ids[1])
		Remove-Item $ids_file -ErrorAction SilentlyContinue
		Write-Log 'stopped'
		Write-Output 'stopped'
		exit 0
	}
	'send' {
		$client = New-Object System.IO.Pipes.NamedPipeClientStream('.', $pipe_name, [System.IO.Pipes.PipeDirection]::Out)
		$client.Connect(10000)
		$writer = New-Object System.IO.StreamWriter($client)
		$writer.AutoFlush = $true
		while ($null -ne ($line = [Console]::In.ReadLine())) { $writer.WriteLine($line) }
		$writer.Dispose()
		exit 0
	}
	'register' {
		"@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" start`r`n" |
			Set-Content -Encoding ascii -NoNewline $startup_file
		Write-Output "registered: $startup_file"
		exit 0
	}
	'unregister' {
		Remove-Item $startup_file -ErrorAction SilentlyContinue
		Write-Output "unregistered: $startup_file $(if (Test-Path $startup_file) { 'IS STILL THERE' } else { 'is gone' })"
		exit 0
	}
}

# ---- supervise: the resident loop ----------------------------------------------------------------------------
Add-Type -Namespace Atelier -Name Windows -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int cx, int cy, uint flags);
'@

# The pilot always opens a window. It is moved off the screen without being activated, and the window that had
# the focus gets it back, so the desk shows nothing; the pilot goes on rendering, which a minimised one may not.
function Hide-PilotWindow([int]$shell_id, [IntPtr]$focus_before) {
	foreach ($attempt in 1..80) {
		Start-Sleep -Milliseconds 100
		foreach ($child in @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$shell_id AND Name='xr-pilot.exe'")) {
			$process = Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue
			if ($null -ne $process -and $process.MainWindowHandle -ne [IntPtr]::Zero) {
				$process.PriorityClass = 'High'
				# SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOZORDER
				[Atelier.Windows]::SetWindowPos($process.MainWindowHandle, [IntPtr]::Zero, -32000, -32000, 0, 0, 0x0015) | Out-Null
				if ($focus_before -ne [IntPtr]::Zero) { [Atelier.Windows]::SetForegroundWindow($focus_before) | Out-Null }
				Write-Log "pilot $($child.ProcessId) window parked off the screen after $($attempt * 100) ms"
				return
			}
		}
	}
	Write-Log 'the pilot showed no window to park'
}

Write-Log "supervisor $PID starting"
while ($true) {
	$focus_before = [Atelier.Windows]::GetForegroundWindow()
	$start = New-Object System.Diagnostics.ProcessStartInfo
	$start.FileName = $env:ComSpec
	$start.Arguments = "/d /s /c `"`"$Pilot`" --agent >> `"$replies_file`" 2>&1`""
	$start.UseShellExecute = $false
	$start.RedirectStandardInput = $true
	$start.CreateNoWindow = $true
	$shell = [System.Diagnostics.Process]::Start($start)
	Set-Content -Encoding ascii -Path $ids_file -Value @($PID, $shell.Id)
	Write-Log "pilot started under shell $($shell.Id)"
	Hide-PilotWindow $shell.Id $focus_before
	while (-not $shell.HasExited) {
		$server = New-Object System.IO.Pipes.NamedPipeServerStream($pipe_name, [System.IO.Pipes.PipeDirection]::In, 1,
			[System.IO.Pipes.PipeTransmissionMode]::Byte, [System.IO.Pipes.PipeOptions]::Asynchronous)
		$waiting = $server.BeginWaitForConnection($null, $null)
		while (-not $waiting.AsyncWaitHandle.WaitOne(500)) { if ($shell.HasExited) { break } }
		if ($shell.HasExited) { $server.Dispose(); break }
		$server.EndWaitForConnection($waiting)
		$reader = New-Object System.IO.StreamReader($server)
		$lines = 0
		while (-not $shell.HasExited) {
			$read = $reader.ReadLineAsync()
			while (-not $read.Wait(500)) { if ($shell.HasExited) { break } }
			if ($shell.HasExited -or $null -eq $read.Result) { break }
			$shell.StandardInput.WriteLine($read.Result)
			$shell.StandardInput.Flush()
			$lines++
		}
		Write-Log "a sender left after $lines lines"
		$reader.Dispose()
		$server.Dispose()
	}
	Write-Log "the pilot exited with $($shell.ExitCode); starting it again in 2 s"
	Start-Sleep -Seconds 2
}
