<#
    reparar-wifi.ps1
    Se ejecuta en cada arranque (tarea programada como SYSTEM).
    1. Espera a que Windows detecte la tarjeta Wi-Fi.
    2. Si la tarjeta ya funciona, no hace nada.
    3. Si no funciona: la habilita, reinstala el controlador en silencio
       (INF con pnputil y/o instalador .exe) y reinicia el dispositivo.
    Todo queda registrado en logs\reparar-wifi.log
#>
param(
    [string]$DriverPath      = (Join-Path $PSScriptRoot 'Driver'),
    [string]$DeviceMatch     = 'MT7921',                 # texto del nombre del dispositivo
    [string]$HardwareIdMatch = 'VEN_14C3&DEV_7961',      # ID de hardware PCI del MT7921
    [string]$ExeArgs         = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART',
    [int]$WaitSeconds        = 90,
    [switch]$Force                                       # reinstalar aunque funcione
)

$ErrorActionPreference = 'Continue'

# ---------- Log ----------
$LogDir  = Join-Path $PSScriptRoot 'logs'
$LogFile = Join-Path $LogDir 'reparar-wifi.log'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
if ((Test-Path $LogFile) -and ((Get-Item $LogFile).Length -gt 1MB)) {
    Move-Item $LogFile "$LogFile.old" -Force
}
function Log([string]$msg) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Output $line
}

# ---------- Funciones ----------
function Get-WifiDevice {
    Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
        $_.FriendlyName -like "*$DeviceMatch*" -or $_.InstanceId -like "*$HardwareIdMatch*"
    } | Select-Object -First 1
}

function Get-WifiAdapter($dev) {
    Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.InterfaceDescription -like "*$DeviceMatch*" -or ($dev -and $_.PnPDeviceID -eq $dev.InstanceId)
    } | Select-Object -First 1
}

function Get-ProblemCode($dev) {
    try {
        (Get-PnpDeviceProperty -InstanceId $dev.InstanceId -KeyName 'DEVPKEY_Device_ProblemCode' -ErrorAction Stop).Data
    } catch { $null }
}

function Test-WifiOk {
    $dev = Get-WifiDevice
    if (-not $dev)              { return $false }
    if ($dev.Status -ne 'OK')   { return $false }
    $na = Get-WifiAdapter $dev
    if (-not $na)               { return $false }
    if ($na.Status -eq 'Disabled') { return $false }
    return $true
}

function Write-State([string]$titulo) {
    $dev = Get-WifiDevice
    if (-not $dev) { Log "$titulo -> dispositivo NO detectado"; return }
    $na  = Get-WifiAdapter $dev
    $ver = $null
    try { $ver = (Get-PnpDeviceProperty -InstanceId $dev.InstanceId -KeyName 'DEVPKEY_Device_DriverVersion' -ErrorAction Stop).Data } catch {}
    Log ("{0} -> '{1}' Estado={2} Clase={3} CodigoProblema={4} Driver={5} Adaptador={6}" -f `
        $titulo, $dev.FriendlyName, $dev.Status, $dev.Class, (Get-ProblemCode $dev), $ver,
        $(if ($na) { "$($na.Name)/$($na.Status)" } else { 'ninguno' }))
}

function Set-NoPowerOff($dev) {
    # Equivale a desmarcar "Permitir que el equipo apague este dispositivo para ahorrar energia"
    try {
        $drvKey = (Get-PnpDeviceProperty -InstanceId $dev.InstanceId -KeyName 'DEVPKEY_Device_Driver' -ErrorAction Stop).Data
        if ($drvKey) {
            $reg = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$drvKey"
            Set-ItemProperty -Path $reg -Name 'PnPCapabilities' -Value 24 -Type DWord -ErrorAction Stop
            Log "Ahorro de energia desactivado para la tarjeta ($reg)"
        }
    } catch { Log "No se pudo ajustar ahorro de energia: $($_.Exception.Message)" }
}

function Enable-Wifi {
    $dev = Get-WifiDevice
    if ($dev -and $dev.Status -ne 'OK') {
        Log "Habilitando dispositivo PnP..."
        try { Enable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false -ErrorAction Stop } catch { Log "Enable-PnpDevice: $($_.Exception.Message)" }
        Start-Sleep -Seconds 5
    }
    $na = Get-WifiAdapter (Get-WifiDevice)
    if ($na -and $na.Status -eq 'Disabled') {
        Log "Habilitando adaptador de red '$($na.Name)'..."
        try { Enable-NetAdapter -Name $na.Name -Confirm:$false -ErrorAction Stop } catch { Log "Enable-NetAdapter: $($_.Exception.Message)" }
        Start-Sleep -Seconds 5
    }
    # Por si Wi-Fi quedo apagado por software (radio)
    if ($na) { netsh interface set interface name="$($na.Name)" admin=enabled 2>&1 | Out-Null }
}

function Install-InfDriver {
    $infs = Get-ChildItem -Path $DriverPath -Filter *.inf -Recurse -ErrorAction SilentlyContinue
    if (-not $infs) { Log "No hay archivos .inf en $DriverPath"; return }
    Log "Instalando controlador INF con pnputil desde $DriverPath ..."
    $out = & pnputil.exe /add-driver (Join-Path $DriverPath '*.inf') /subdirs /install 2>&1
    $out | ForEach-Object { Log "  pnputil: $_" }
    Log "pnputil codigo de salida: $LASTEXITCODE"
    & pnputil.exe /scan-devices 2>&1 | Out-Null
    Start-Sleep -Seconds 10
}

function Install-ExeDriver {
    $exe = Get-ChildItem -Path $DriverPath -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { return }
    Log "Ejecutando instalador $($exe.Name) $ExeArgs ..."
    try {
        $p = Start-Process -FilePath $exe.FullName -ArgumentList $ExeArgs -Wait -PassThru -WindowStyle Hidden -ErrorAction Stop
        Log "Instalador termino con codigo $($p.ExitCode)"
    } catch { Log "Error ejecutando instalador: $($_.Exception.Message)" }
    & pnputil.exe /scan-devices 2>&1 | Out-Null
    Start-Sleep -Seconds 10
}

function Restart-WifiDevice {
    $dev = Get-WifiDevice
    if (-not $dev) { return }
    Log "Reiniciando dispositivo $($dev.InstanceId) ..."
    & pnputil.exe /restart-device "$($dev.InstanceId)" 2>&1 | ForEach-Object { Log "  pnputil: $_" }
    Start-Sleep -Seconds 8
}

# ---------- Principal ----------
Log "==================== Inicio (usuario: $env:USERNAME) ===================="

# 1. Esperar a que Windows enumere la tarjeta
$t = 0
while (-not (Get-WifiDevice) -and $t -lt $WaitSeconds) { Start-Sleep -Seconds 5; $t += 5 }
Start-Sleep -Seconds 10   # margen para que cargue el controlador
Write-State 'Estado inicial'

if ((Test-WifiOk) -and -not $Force) {
    Log "La Wi-Fi funciona correctamente. No se hace nada."
    exit 0
}

# 2. Intento rapido: solo habilitar
Enable-Wifi
if ((Test-WifiOk) -and -not $Force) {
    Set-NoPowerOff (Get-WifiDevice)
    Write-State 'Reparado solo habilitando'
    exit 0
}

# 3. Reinstalar controlador INF
Install-InfDriver
Enable-Wifi
if (-not (Test-WifiOk)) { Restart-WifiDevice; Enable-Wifi }

# 4. Si sigue fallando y hay un .exe, usarlo
if (-not (Test-WifiOk)) {
    Install-ExeDriver
    Enable-Wifi
    if (-not (Test-WifiOk)) { Restart-WifiDevice; Enable-Wifi }
}

$dev = Get-WifiDevice
if ($dev) { Set-NoPowerOff $dev }

if (Test-WifiOk) {
    Write-State 'RESULTADO: Wi-Fi OK'
    exit 0
} else {
    Write-State 'RESULTADO: Wi-Fi SIGUE FALLANDO'
    exit 1
}
