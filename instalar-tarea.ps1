<#
    instalar-tarea.ps1
    Copia el script y el controlador a C:\ProgramData\ConectarWifi y crea una
    tarea programada que se ejecuta como SYSTEM al encender y al iniciar sesion.

    Uso (como Administrador):
      powershell -ExecutionPolicy Bypass -File instalar-tarea.ps1
      powershell -ExecutionPolicy Bypass -File instalar-tarea.ps1 -BloquearDriversWindowsUpdate
#>
param(
    [string]$Origen = (Join-Path $PSScriptRoot 'Driver'),
    [string]$Destino = "$env:ProgramData\ConectarWifi",
    [switch]$MantenerInicioRapido,           # por defecto se DESACTIVA el inicio rapido
    [switch]$BloquearDriversWindowsUpdate    # evita que Windows Update cambie controladores
)

$TaskName = 'ConectarWifi - Reparar controlador Wi-Fi'

# --- Verificar administrador ---
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host "Ejecuta este script como Administrador." -ForegroundColor Red; exit 1 }

# --- Verificar controlador ---
$hayInf = Get-ChildItem -Path $Origen -Filter *.inf -Recurse -ErrorAction SilentlyContinue
$hayExe = Get-ChildItem -Path $Origen -Filter *.exe -ErrorAction SilentlyContinue
if (-not $hayInf -and -not $hayExe) {
    Write-Host "No se encontro ningun .inf ni .exe en: $Origen" -ForegroundColor Red
    Write-Host "Copia el controlador Wi-Fi a la carpeta 'Driver' junto a este script." -ForegroundColor Yellow
    exit 1
}

# --- Copiar archivos ---
Write-Host "Copiando archivos a $Destino ..."
New-Item -ItemType Directory -Path "$Destino\Driver" -Force | Out-Null
Copy-Item -Path (Join-Path $PSScriptRoot 'reparar-wifi.ps1') -Destination $Destino -Force
Copy-Item -Path (Join-Path $Origen '*') -Destination "$Destino\Driver" -Recurse -Force

# Solo SYSTEM y Administradores pueden modificar la carpeta (el script corre como SYSTEM)
icacls $Destino /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-32-545:(OI)(CI)RX" | Out-Null

# --- Crear tarea programada ---
$script = "$Destino\reparar-wifi.ps1"
$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""

$tStartup = New-ScheduledTaskTrigger -AtStartup
$tStartup.Delay = 'PT15S'
$tLogon = New-ScheduledTaskTrigger -AtLogOn
$tLogon.Delay = 'PT10S'

$principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
$settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 15)

Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($tStartup, $tLogon) `
    -Principal $principal -Settings $settings `
    -Description 'Reinstala en silencio el controlador Wi-Fi MediaTek MT7921 si no funciona al arrancar.' | Out-Null
Write-Host "Tarea programada creada: $TaskName" -ForegroundColor Green

# --- Inicio rapido (Fast Startup) ---
if (-not $MantenerInicioRapido) {
    Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' `
        -Name 'HiberbootEnabled' -Value 0 -Type DWord
    Write-Host "Inicio rapido DESACTIVADO (el apagado ahora es un apagado completo)." -ForegroundColor Green
}

# --- Evitar que Windows Update reemplace controladores ---
if ($BloquearDriversWindowsUpdate) {
    $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    New-Item -Path $wu -Force | Out-Null
    Set-ItemProperty -Path $wu -Name 'ExcludeWUDriversInQualityUpdate' -Value 1 -Type DWord
    Write-Host "Windows Update ya no instalara controladores." -ForegroundColor Green
}

# --- Ejecutar una vez para probar ---
Write-Host "Ejecutando la reparacion una vez para probar..."
Start-ScheduledTask -TaskName $TaskName
Write-Host "Listo. Revisa el registro en: $Destino\logs\reparar-wifi.log" -ForegroundColor Cyan
