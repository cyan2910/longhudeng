@echo off
chcp 65001 >nul
setlocal

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
cd /d "%ROOT%"

where node >nul 2>&1
if %ERRORLEVEL%==0 (
    node "%ROOT%\server\server.mjs" "%ROOT%"
    goto :DONE
)

py -3 -c "import sys" >nul 2>&1
if %ERRORLEVEL%==0 (
    py -3 "%ROOT%\server\server.py" "%ROOT%"
    goto :DONE
)

python -c "import sys" >nul 2>&1
if %ERRORLEVEL%==0 (
    python "%ROOT%\server\server.py" "%ROOT%"
    goto :DONE
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\server\server.ps1" -Root "%ROOT%"

:DONE
if not %ERRORLEVEL%==0 (
    echo.
    echo 启动失败（错误码: %ERRORLEVEL%）。请确认已完整解压压缩包后重试。
    pause
)
endlocal
