# conectar-wifi

Reinstalación automática y silenciosa del controlador Wi-Fi **MediaTek Wi-Fi 6 MT7921**
(Lenovo, Windows 11) cada vez que el equipo arranca, para el caso en que la tarjeta
funciona tras instalar el controlador pero se deshabilita al reiniciar.

## Archivos

| Archivo | Para qué sirve |
|---|---|
| `INSTALAR.bat` | Doble clic. Copia todo a `C:\ProgramData\ConectarWifi` y crea la tarea programada. |
| `reparar-wifi.ps1` | Lo que se ejecuta en cada arranque (como SYSTEM, oculto). |
| `DIAGNOSTICO.bat` | Genera `diagnostico-wifi.txt` en el Escritorio para buscar la causa real. |
| `desinstalar-tarea.ps1` | Quita la tarea y los archivos. |
| `Driver\` | **Aquí va tu controlador.** |

## Pasos

1. **Prepara el controlador en la carpeta `Driver\`** (lo más fiable es usar el INF):
   - Si tienes el instalador de Lenovo (`.exe`), extráelo sin instalar:
     `instalador.exe /VERYSILENT /DIR=C:\temp\wlan /EXTRACT="YES"`
     y copia el contenido de `C:\temp\wlan` (los `.inf`, `.sys`, `.cat`) dentro de `Driver\`.
   - O bien, en un momento en que la Wi-Fi **sí** funcione, exporta el controlador
     que está instalado (CMD como administrador):
     `pnputil /export-driver * C:\temp\exportados`
     y copia a `Driver\` la carpeta `mtkwl...` que contiene el `.inf` de MediaTek.
   - También puedes dejar solo el `.exe` dentro de `Driver\`; el script lo ejecutará con
     `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART` si el INF no basta.
2. Copia la carpeta completa del proyecto al equipo y haz **doble clic en `INSTALAR.bat`**
   (acepta el aviso de administrador).
3. Reinicia y revisa el registro: `C:\ProgramData\ConectarWifi\logs\reparar-wifi.log`.

## Qué hace en cada arranque

1. Espera hasta 90 s a que Windows detecte la tarjeta (`PCI\VEN_14C3&DEV_7961`).
2. Si la Wi-Fi ya funciona → no hace nada (no reinstala innecesariamente).
3. Si no: la habilita (dispositivo y adaptador de red); si sigue mal, reinstala el
   controlador con `pnputil /add-driver ... /install`, reinicia el dispositivo y, como
   último recurso, ejecuta el `.exe`.
4. Desactiva "Permitir que el equipo apague este dispositivo para ahorrar energía".

La tarea se dispara **al encender** y **al iniciar sesión**. El instalador además:

- **Desactiva el Inicio rápido** (con él activo, "Apagar" es en realidad una hibernación y
  el controlador puede quedar en mal estado). Para no tocarlo: `-MantenerInicioRapido`.
- Opcional: impedir que Windows Update reemplace controladores:
  `powershell -ExecutionPolicy Bypass -File instalar-tarea.ps1 -BloquearDriversWindowsUpdate`

## Buscar la causa real

Como ya cambiaste la tarjeta y actualizaste la BIOS, el problema es de software en ese
Windows. Ejecuta `DIAGNOSTICO.bat` justo después de un reinicio en el que falló y revisa:

- **Software de congelamiento** (Deep Freeze, Reboot Restore, Shadow Defender, UWF): si
  "todo vuelve al estado original" al reiniciar, esto es lo primero a descartar.
- **CodigoProblema 22** = deshabilitado; **10/43** = el controlador no arranca.
- **setupapi.dev.log**: si en cada arranque aparece otra versión del controlador, es
  Windows Update / Lenovo Vantage reemplazándolo → usa `-BloquearDriversWindowsUpdate`.
- Restricciones de instalación de dispositivos por directiva.

Si nada de eso aparece, lo más limpio es: desinstalar el dispositivo marcando
"Intentar quitar el controlador", borrar las versiones viejas con
`pnputil /delete-driver oemXX.inf /uninstall /force`, instalar una sola versión y
desactivar el Inicio rápido. Si aun así falla, una reinstalación limpia de Windows 11
lo resolverá (la tarea programada es un parche mientras tanto).
