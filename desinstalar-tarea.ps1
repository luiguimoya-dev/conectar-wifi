<#
    desinstalar-tarea.ps1  -  Quita la tarea programada y los archivos copiados.
    No reactiva el inicio rapido ni revierte la politica de Windows Update.
#>
$TaskName = 'ConectarWifi - Reparar controlador Wi-Fi'
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item -Path "$env:ProgramData\ConectarWifi" -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Tarea y archivos eliminados." -ForegroundColor Green
