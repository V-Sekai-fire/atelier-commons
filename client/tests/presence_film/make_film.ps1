# SPDX-License-Identifier: MIT
# The film of who is sent whom, from the folder of one run:
#   .\make_film.ps1 -Run DIR -Out DIR [-Film film.json]
# DIR of the run holds the tapes (*.packets, *.events), and server.txt, what the footer says of the server. First the pictures of the floor under
# each walker are made and read, then the film: PNG pictures as the master, and an H.264 film from them.
param(
	[Parameter(Mandatory)][string]$Run,
	[Parameter(Mandatory)][string]$Out,
	[string]$Film = "$PSScriptRoot\film.json",
	[string]$Engine = $env:GODOT,
	[string]$Patterns = '~/vis-film/patterns'
)
$ErrorActionPreference = 'Stop'
if (-not $Engine) { throw 'name the engine in -Engine or in GODOT' }
$Run = (Resolve-Path $Run).Path.Replace('\', '/')
$Film = (Resolve-Path $Film).Path.Replace('\', '/')
New-Item -ItemType Directory -Force "$Out\feet", "$Out\master" | Out-Null
$Out = (Resolve-Path $Out).Path.Replace('\', '/')
Get-ChildItem "$Out/feet", "$Out/master" -File | Remove-Item -Confirm:$false
$client = (Resolve-Path "$PSScriptRoot\..\..").Path

function Invoke-Engine([string[]]$Before, [string[]]$After) {
	$all = @('--path', $client, '--position', '-4000,100') + $Before +
		@('--script', 'res://tests/presence_film/presence_film.gd', '--', "--film=$Film", "--run=$Run") + $After
	& $Engine @all
	if ($LASTEXITCODE -ne 0) { throw "the engine ended with $LASTEXITCODE" }
}

function Get-LinuxPath([string]$Path) { '/mnt/' + $Path.Substring(0, 1).ToLower() + $Path.Substring(2).Replace('\', '/') }

Invoke-Engine @() @("--feet=$Out/feet")
$reader = Get-LinuxPath "$PSScriptRoot\read_floor.py"
$linuxRun = Get-LinuxPath $Run
wsl.exe -e bash -lc ("cd $Patterns && nice -n 19 taskset -c 0 pixi run python '$reader' feet '$(Get-LinuxPath "$Out/feet")' " +
	"'$linuxRun/floor.tsv'")
if ($LASTEXITCODE -ne 0) { throw 'the floor was not read' }

# A film is as large as the project's window, whatever --resolution says.
$override = "$client\override.cfg"
if (Test-Path $override) { throw "$override is there already" }
[IO.File]::WriteAllText($override, "[display]`nwindow/size/viewport_width=1920`nwindow/size/viewport_height=1080`n")
try {
	Invoke-Engine @('--write-movie', "$Out/master/film.png", '--fixed-fps', '60') @()
} finally {
	Remove-Item $override -Confirm:$false
}
ffmpeg -y -loglevel error -framerate 60 -i "$Out/master/film%08d.png" -c:v libx264 -crf 16 -preset slow `
	-pix_fmt yuv420p -movflags +faststart "$Out/film.mp4"
if ($LASTEXITCODE -ne 0) { throw 'ffmpeg failed' }
$rows = [math]::Ceiling((Get-ChildItem "$Out/master" -Filter *.png).Count / 360)
ffmpeg -y -loglevel error -i "$Out/film.mp4" -vf "fps=1,scale=640:-1,tile=6x$rows" -frames:v 1 "$Out/sheet.png"
ffprobe -v error -show_entries stream=width,height,avg_frame_rate,nb_frames,pix_fmt -of default=nw=1 "$Out/film.mp4"
