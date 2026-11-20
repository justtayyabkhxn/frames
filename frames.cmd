@echo off
setlocal
chcp 65001 >nul
if not exist "%~dp0standalone\server.mjs" (echo   Extract the whole Frames zip first, then run frames.cmd from that folder.& pause & exit /b 1)
rem Downloads trust the Windows certificate store (antivirus HTTPS scanning, company proxies), as curl.exe does
set NODE_USE_SYSTEM_CA=1
set "NODE=%~dp0tools\node\node.exe"
if exist "%NODE%" goto run
:boot
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0standalone\bootstrap-node.ps1" && goto booted
echo.
choice /c RQ /n /m "   Press R to try again or Q to quit: "
if errorlevel 2 exit /b 1
goto boot
:booted
set FRAMES_BANNER_SHOWN=1
:run
"%NODE%" --no-warnings "%~dp0standalone\server.mjs" %*
rem Any failure (negative crash codes included) keeps the window open; Ctrl+C and other stops exit 0 and close it
if %errorlevel% neq 0 (pause & exit /b %errorlevel%)
