@echo off
rem Usage: build_one.bat <source dir> <name>
call "%USERPROFILE%\work\portable-msvc-dl\msvc\setup_x64.bat"
set "ENV=%USERPROFILE%\work\pixal3d-win\build\.pixi\envs\default"
set "CUDA_HOME=%ENV%\Library"
set "CUDA_PATH=%ENV%\Library"
set "DISTUTILS_USE_SDK=1"
set "INCLUDE=%INCLUDE%;%ENV%\Library\include\targets\x64;%ENV%\Library\include\targets\x64\cccl"
set "TORCH_CUDA_ARCH_LIST=8.6;8.9;12.0"
set "PATH=%ENV%;%ENV%\Scripts;%ENV%\Library\bin;%PATH%"
cd /d %1
where cl nvcc
"%ENV%\python.exe" -m pip wheel . --no-deps --no-build-isolation -w "%USERPROFILE%\work\pixal3d-win\wheels" -v
echo BUILD_EXIT=%ERRORLEVEL%
