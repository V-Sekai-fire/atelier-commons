$r = "$env:USERPROFILE\work\pixal3d-win"
$env:PIXAL3D_HOME = "$r\home"; $env:PIXAL3D_OUT = "$r\out\s2_mv_win"
$env:HF_HOME = "$r\home\hf"; $env:HF_HUB_OFFLINE = "1"; $env:TORCH_HOME = "$r\home\torch"
$env:ATTN_BACKEND = "sdpa"; $env:SPARSE_ATTN_BACKEND = "flash_attn"
$env:PYTHONPATH = "$r\pipe\pipeline;$r\pipe\pipeline\shims;$r\pipe\tools\uvraster;$r\home\space;$r\na2d"
$env:NA2D_SLANG_DIR = "$r\na2d"; $env:NA2D_LOG = "1"
$q = "$env:USERPROFILE\Desktop\atelier-image-bakeoff\qwen"
$env:PIXAL3D_IMAGE = "$q\s2_d_bust_front.png"; $env:PIXAL3D_VIEWS = "90,0:$q\s2_e_bust_left.png"
New-Item -ItemType Directory -Force $env:PIXAL3D_OUT | Out-Null
$sw = [Diagnostics.Stopwatch]::StartNew()
& "$r\runtime\.pixi\envs\default\python.exe" "$r\pipe\pipeline\generate.py" *> "$env:PIXAL3D_OUT\log.txt"
"exit $LASTEXITCODE in $([int]$sw.Elapsed.TotalSeconds) s"
