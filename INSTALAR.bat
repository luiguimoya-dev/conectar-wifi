@echo off
:: Doble clic para instalar. Pide permisos de administrador automaticamente.
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar-tarea.ps1"
echo.
pause
