@echo off
rem Build driftwin (driftwm-style infinite canvas window manager for Windows)
rem Requires: Visual Studio Build Tools (cl.exe) OR MinGW-w64 (gcc.exe) on PATH.
setlocal
if not exist build mkdir build
where cl >nul 2>nul
if %errorlevel%==0 (
  echo [build] using MSVC cl.exe
  cl /nologo /O2 /W3 /MT /Fo:build\ /Fe:build\driftwin.exe src\main.c user32.lib gdi32.lib comdlg32.lib shell32.lib
  goto :done
)
where gcc >nul 2>nul
if %errorlevel%==0 (
  echo [build] using MinGW-w64 gcc
  gcc -O2 -s -municode -Wall -o build\driftwin.exe src\main.c -luser32 -lgdi32 -lcomdlg32 -lshell32
  goto :done
)
echo [build] ERROR: no C compiler found. Install "Desktop development with C++" from Visual Studio, or MinGW-w64.
exit /b 1
:done
if exist build\driftwin.exe (
  echo [build] OK: build\driftwin.exe
  copy /y config.toml build\config.toml >nul
) else (
  echo [build] FAILED
  exit /b 1
)
