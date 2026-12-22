@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Anime Atelier - Set Up Cloth Baking
pushd "%~dp0" || exit /b 1
if not exist "bin\node.exe" goto incomplete
if not exist "companion\windows\setup.mjs" goto incomplete
echo This optional step downloads Python, a pinned llvm-mingw C toolchain, the
echo NeDO cloth solvers and their dependencies. It requires Git and an internet
echo connection. No separate compiler install is needed. See README.txt.
echo.
"%SystemRoot%\System32\choice.exe" /M "Set up cloth baking for your user account"
if not "%errorlevel%"=="1" goto cancel
"bin\node.exe" "companion\windows\setup.mjs"
set "code=%errorlevel%"
pause
popd
exit /b %code%
:incomplete
echo Select Extract All on the original ZIP, then run setup from the extracted folder.
pause
popd
exit /b 1
:cancel
popd
exit /b 1
