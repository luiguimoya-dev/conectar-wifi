<#
    diagnostico.ps1  -  Recoge informacion para encontrar la causa real del fallo.
    Ejecutar como Administrador DESPUES de un reinicio en el que la Wi-Fi fallo.
    Genera diagnostico-wifi.txt en el Escritorio.
#>
$out = Join-Path ([Environment]::GetFolderPath('Desktop')) 'diagnostico-wifi.txt'
function S([string]$t) { "`r`n===== $t =====" }

& {
    S 'Equipo'
    Get-CimInstance Win32_ComputerSystemProduct | Format-List Vendor, Name, Version
    Get-CimInstance Win32_BIOS | Format-List SMBIOSBIOSVersion, ReleaseDate
    Get-CimInstance Win32_OperatingSystem | Format-List Caption, Version, BuildNumber

    S 'Dispositivo Wi-Fi (MT7921 / VEN_14C3&DEV_7961)'
    $dev = Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object {
        $_.FriendlyName -like '*MT7921*' -or $_.InstanceId -like '*VEN_14C3&DEV_7961*' }
    $dev | Format-List FriendlyName, Status, Class, InstanceId, Present
    foreach ($d in $dev) {
        Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName DEVPKEY_Device_ProblemCode,
            DEVPKEY_Device_DriverVersion, DEVPKEY_Device_DriverInfPath, DEVPKEY_Device_DriverDate -ErrorAction SilentlyContinue |
            Format-Table KeyName, Data -AutoSize
    }

    S 'Adaptadores de red'
    Get-NetAdapter -IncludeHidden | Format-Table Name, InterfaceDescription, Status, AdminStatus -AutoSize

    S 'Radios (modo avion / Wi-Fi apagado)'
    netsh wlan show interfaces
    Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\RadioManagement\SystemRadioState' -ErrorAction SilentlyContinue

    S 'Controladores MediaTek en el almacen (DriverStore)'
    pnputil /enum-drivers | Out-String -Stream | Select-String -Context 2,6 -Pattern 'mtkwl|MediaTek|mt7921'

    S 'Servicio WLAN AutoConfig'
    Get-Service WlanSvc | Format-List Status, StartType

    S 'Inicio rapido (HiberbootEnabled: 1 = activo)'
    (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -ErrorAction SilentlyContinue).HiberbootEnabled

    S 'Politica drivers por Windows Update (1 = bloqueado)'
    (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction SilentlyContinue).ExcludeWUDriversInQualityUpdate

    S 'Software de congelamiento / restauracion al reiniciar'
    Get-Service -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match 'DFServ|DeepFreeze|Shadow|RebootRestore|Rollback|Drvbak|Faronics|Reborn' -or
        $_.DisplayName -match 'Deep Freeze|Reboot Restore|Rollback|Shadow Defender|Toolwiz|Returnil' } |
        Format-Table Name, DisplayName, Status -AutoSize
    try { uwfmgr.exe get-config 2>&1 } catch { 'UWF no instalado' }

    S 'Directivas que restringen instalacion de dispositivos'
    Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceInstall\Restrictions' -ErrorAction SilentlyContinue

    S 'Ultimas instalaciones del dispositivo (setupapi.dev.log)'
    $log = "$env:windir\INF\setupapi.dev.log"
    if (Test-Path $log) { Select-String -Path $log -Pattern 'VEN_14C3&DEV_7961|mtkwl' | Select-Object -Last 40 | ForEach-Object { $_.Line } }

    S 'Eventos del sistema relacionados (ultimos 3 dias)'
    Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=(Get-Date).AddDays(-3)} -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match 'MT7921|MediaTek|mtkwl|VEN_14C3' -or $_.ProviderName -match 'mtkwl|WLAN' } |
        Select-Object -First 40 TimeCreated, Id, ProviderName, Message | Format-List

    S 'Registro del script de reparacion'
    Get-Content "$env:ProgramData\ConectarWifi\logs\reparar-wifi.log" -Tail 60 -ErrorAction SilentlyContinue
} *>&1 | Out-File -FilePath $out -Encoding UTF8 -Width 300

Write-Host "Diagnostico guardado en: $out" -ForegroundColor Green
