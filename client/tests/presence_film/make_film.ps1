# SPDX-License-Identifier: MIT
# The film of who is shown to whom, from the folder of one run:
#   .\make_film.ps1 -Run DIR -Out DIR [-Film film.json] [-OldClient DIR] [-JoinOnly]
# The folder holds the tapes (*.packets, *.events, *.live), server.txt (what the footer says of the server),
# real_clients.txt (how many of the crowd are) and verdicts.tsv (the judge's word on each tape). Segments with
# "client": "old" are drawn by the client in OldClient, a client/ directory that gets a copy of this one's film. For each
# client the floor under the walkers is drawn and read first, and then the film: PNG pictures as the master, and H.264.
# -JoinOnly draws nothing and joins the masters that are in Out. The film must have as many frames as they have together.
param(
	[Parameter(Mandatory)][string]$Run,
	[Parameter(Mandatory)][string]$Out,
	[string]$Film = "$PSScriptRoot\film.json",
	[string]$OldClient = '',
	[string]$Engine = $env:GODOT,
	[string]$Patterns = '~/vis-film/patterns',
	[switch]$JoinOnly
)
$ErrorActionPreference = 'Stop'
if (-not $Engine) { throw 'name the engine in -Engine or in GODOT' }
$Run = (Resolve-Path $Run).Path.Replace('\', '/')
if (Test-Path "$Run/TRIAL") { throw "$Run holds a trial, and no film is made of it" }
$Film = (Resolve-Path $Film).Path.Replace('\', '/')
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path.Replace('\', '/')

function Get-LinuxPath([string]$Path) { '/mnt/' + $Path.Substring(0, 1).ToLower() + $Path.Substring(2).Replace('\', '/') }

function Invoke-Engine([string]$Client, [string]$Which, [string[]]$Before, [string[]]$After) {
	$all = @('--path', $Client, '--position', '-4000,100') + $Before +
		@('--script', 'res://tests/presence_film/presence_film.gd', '--', "--film=$Film", "--run=$Run", "--client=$Which") + $After
	& $Engine @all
	if ($LASTEXITCODE -ne 0) { throw "the engine ended with $LASTEXITCODE" }
}

function Export-Part([string]$Client, [string]$Which) {
	$feet = "$Out/$Which/feet"
	$master = "$Out/$Which/master"
	New-Item -ItemType Directory -Force $feet, $master | Out-Null
	Get-ChildItem $feet, $master -File | Remove-Item -Confirm:$false
	Invoke-Engine $Client $Which @() @("--feet=$feet")
	wsl.exe -e bash -lc ("cd $Patterns && nice -n 19 taskset -c 0 pixi run python -B '$(Get-LinuxPath "$PSScriptRoot\read_floor.py")' " +
		"feet '$(Get-LinuxPath $feet)' '$(Get-LinuxPath $Run)/floor_$Which.tsv'")
	if ($LASTEXITCODE -ne 0) { throw 'the floor was not read' }
	# A film is as large as the project's window, whatever --resolution says.
	$override = "$Client\override.cfg"
	if (Test-Path $override) { throw "$override is there already" }
	[IO.File]::WriteAllText($override, "[display]`nwindow/size/viewport_width=1920`nwindow/size/viewport_height=1080`n")
	try {
		Invoke-Engine $Client $Which @('--write-movie', "$master/film.png", '--fixed-fps', '60') @()
	} finally {
		Remove-Item $override -Confirm:$false
	}
}

$whiches = @((Get-Content -Raw $Film | ConvertFrom-Json).segments | ForEach-Object { if ($_.client) { $_.client } else { 'new' } } | Select-Object -Unique)
if ($whiches -contains 'old' -and -not $OldClient -and -not $JoinOnly) { throw 'name the old client in -OldClient' }
$inputs = @()
$pads = ''
$frames = 0
foreach ($which in $whiches) {
	if (-not $JoinOnly) {
		$client = (Resolve-Path "$PSScriptRoot\..\..").Path
		if ($which -eq 'old') {
			$client = (Resolve-Path $OldClient).Path
			New-Item -ItemType Directory -Force "$client\tests\presence_film" | Out-Null
			Copy-Item "$PSScriptRoot\*" "$client\tests\presence_film" -Exclude '*.uid' -Force
		}
		Export-Part $client $which
	}
	$count = @(Get-ChildItem "$Out/$which/master" -Filter 'film*.png').Count
	if ($count -eq 0) { throw "the part $which has no pictures" }
	$pads += "[$($inputs.Count / 4):v]"
	$inputs += @('-framerate', '60', '-i', "$Out/$which/master/film%08d.png")
	$frames += $count
	"part $which $count frames"
}
ffmpeg -y -loglevel error @inputs -filter_complex "${pads}concat=n=$($whiches.Count):v=1:a=0[film]" -map '[film]' -c:v libx264 -crf 16 -preset slow `
	-pix_fmt yuv420p -movflags +faststart "$Out/film.mp4"
if ($LASTEXITCODE -ne 0) { throw 'ffmpeg failed' }
$joined = [int](ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of default=nw=1:nk=1 "$Out/film.mp4")
if ($joined -ne $frames) { throw "the film has $joined frames and its parts have $frames" }
$rows = [math]::Ceiling($frames / 360)
ffmpeg -y -loglevel error -i "$Out/film.mp4" -vf "fps=1,scale=640:-1,tile=6x$rows" -frames:v 1 "$Out/sheet.png"
ffprobe -v error -show_entries stream=width,height,avg_frame_rate,nb_frames,pix_fmt -of default=nw=1 "$Out/film.mp4"
