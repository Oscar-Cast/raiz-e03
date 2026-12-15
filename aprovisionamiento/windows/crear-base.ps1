<#
.SYNOPSIS
  Crea, una sola vez, la imagen base de Windows Server 2025 de la que crear-vm.ps1 hace clones
  enlazados (#70, propuesta de imagen base).

.DESCRIPTION
  crear-base.ps1 -Tipo core|gui [-Reconstruir]
    core -> raiz-base-ws2025-core (Server Core, para ben-cor-dc01)
    gui  -> raiz-base-ws2025-gui  (con escritorio, para ben-cor-mail01)
  1. Instalación desatendida de VirtualBox desde la ISO, con Guest Additions (base-postinstall.cmd).
  2. Por guestcontrol, base-preparar.ps1: OpenSSH Server instalado sin arrancar y Tailscale instalado
     sin unirse a la tailnet; sin llaves de host, sin estado de Tailscale ni respuestas de instalación.
     Deja las respuestas de sysprep (OOBE sin preguntas) y SetupComplete.cmd + raiz-clon.ps1, que en el
     primer arranque de cada clon le ponen nombre y contraseña temporal desde las guest properties.
  3. sysprep /generalize /oobe /shutdown /mode:vm (cada clon sale con SID propio, como necesita el DC).
  4. Saca la ISO y los discos auxiliares y toma la instantánea "base".
  La base no tiene identidad: ni nombre de la ficha, ni IP, ni llaves, ni nodo en Tailscale. Si
  cambia scripts/preparar-vm-windows.ps1 no hay que rehacerla (eso corre en cada clon).
  La instalación usa una contraseña temporal aleatoria que muere con la base (sysprep la conserva en
  la cuenta, pero cada clon cambia la del Administrador y la de "ansible").

  Límite de tiempo en cada espera; si se agota, captura de pantalla, borra la base y reintenta una vez.
  No usa secretos del vault.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-base.ps1 -Tipo core
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('core', 'gui')][string]$Tipo,
  [switch]$Reconstruir,
  [string]$Iso,
  # Sin -Carpeta: la carpeta por omisión de VirtualBox (VBoxManage setproperty machinefolder <ruta>)
  [string]$Carpeta,
  [int]$MinutosInstalacion = 90,
  # Con ventana: sin ella (headless), Windows 11 frena el proceso de la VM para ahorrar energía y
  # Windows invitado se congela (reloj detenido, "TM: Giving up catch-up"; pruebas del #70).
  [ValidateSet('gui', 'headless')][string]$Ventana = 'gui'
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'comun.ps1')
if (-not $Carpeta) { $Carpeta = Get-CarpetaVms }

$base = "raiz-base-ws2025-$Tipo"
$carpetaVm = Join-Path $Carpeta $base
$escritorio = $Tipo -eq 'gui'
$maquinas = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'maquinas.psd1')
# El disco de la base es el de los clones: el mayor de los perfiles que la usan
$discoGB = ($maquinas.Values | Where-Object { [bool]$_.Escritorio -eq $escritorio } | ForEach-Object { $_.DiscoGB } | Measure-Object -Maximum).Maximum
if (-not $discoGB) { $discoGB = 40 }

if (Test-Vm $base) {
  if (-not $Reconstruir) { throw "Ya existe la base $base; usa -Reconstruir para rehacerla (borra la actual)." }
  $clones = @(& $vbm list vms | ForEach-Object { if ($_ -match '^"(.+)" ') { $Matches[1] } } | Where-Object {
      $_ -ne $base -and ((& $vbm showvminfo $_ --machinereadable 2>$null) -match [regex]::Escape("\$base\")) })
  if ($clones) { throw "No borro ${base}: estas VMs son clones enlazados suyos: $($clones -join ', ')" }
  Remove-VmCompleta $base $carpetaVm
}
if (Test-Path $carpetaVm) { throw "Ya existe la carpeta $carpetaVm (restos de otra VM); no la toco." }
if (-not $Iso) {
  $Iso = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter '*SERVER_EVAL_x64FRE_es-es.iso' -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
  if (-not $Iso) { throw 'No encontré la ISO de Windows Server 2025 (evaluación, es-es) en Descargas; usa -Iso <ruta>' }
}
$imagen = 0
foreach ($l in (Invoke-Vbm unattended detect --iso=$Iso --machine-readable)) {
  if ($l -notmatch '^\s*ImageIndex(\d+)="([^"]*)"') { continue }
  $num = [int]$Matches[1]; $nombreImagen = $Matches[2]   # el siguiente -match sobrescribe $Matches
  if ($nombreImagen -match 'Standard' -and ($nombreImagen -match 'escritorio|Desktop') -eq $escritorio) { $imagen = $num; break }
}
if (-not $imagen) { throw "No encontré la imagen Standard ($Tipo) en $Iso" }

$total = [Diagnostics.Stopwatch]::StartNew()
function Write-Paso([string]$t) { Write-Host ("{0:HH:mm:ss} {1}: {2}" -f (Get-Date), $base, $t) }

function New-Base {
  $temporal = New-ClaveTemporal
  $archivoClave = Join-Path $env:TEMP "raiz-$base-clave.txt"
  [IO.File]::WriteAllText($archivoClave, $temporal)
  try {
    Write-Paso 'crear e instalar desde la ISO'
    Invoke-Vbm createvm --name $base --ostype Windows2025_64 --basefolder $Carpeta --register | Out-Null
    # 4 vCPU: con 2, el firmware EFI se colgaba al arrancar (primeras pruebas del #70)
    Invoke-Vbm modifyvm $base --cpus 4 --memory 3072 --vram 32 --graphicscontroller vboxsvga `
      --firmware efi --ioapic on --rtc-use-utc on --audio-enabled off --nic1 nat --nic-type1 82540EM | Out-Null
    Invoke-Vbm storagectl $base --name SATA --add sata --controller IntelAhci --portcount 4 --bootable on --hostiocache on | Out-Null
    $vdi = Join-Path $carpetaVm "$base.vdi"
    Invoke-Vbm createmedium disk --filename $vdi --size ($discoGB * 1024) --format VDI | Out-Null
    # Sin --discard: Windows Setup se colgaba con las órdenes de discard (primeras pruebas del #70)
    Invoke-Vbm storageattach $base --storagectl SATA --port 0 --device 0 --type hdd --nonrotational on --medium $vdi | Out-Null
    $plantilla = Join-Path $PSScriptRoot 'base-postinstall.cmd'
    # La clave temporal va por archivo (no en la línea de comandos: se vería en la lista de procesos)
    Invoke-Vbm unattended install $base --iso=$Iso --image-index=$imagen `
      --user=ansible --full-user-name=ansible --user-password-file=$archivoClave --admin-password-file=$archivoClave `
      --hostname="raiz-base.lab.litoralcafe.mx" --language=es-ES --locale=es_MX --country=MX `
      --time-zone=America/Mexico_City --install-additions `
      --post-install-template=$plantilla | Out-Null
    Invoke-Vbm startvm $base --type $Ventana | Out-Null
    # El DVD pide "presione cualquier tecla" y luego el menú del instalador: se contesta con Enter
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep 2
      $ErrorActionPreference = 'Continue'; & $vbm controlvm $base keyboardputscancode 1c 9c 2>&1 | Out-Null
    }
    $ErrorActionPreference = 'Stop'
    Wait-Invitado $base $archivoClave $MinutosInstalacion $vdi

    Write-Paso 'preparar (OpenSSH y Tailscale sin identidad)'
    Copy-AlInvitado $base $archivoClave 'C:\ProgramData\raiz' @((Join-Path $PSScriptRoot 'base-preparar.ps1'))
    $salida = Invoke-Invitado $base $archivoClave "& 'C:\ProgramData\raiz\base-preparar.ps1'" 1200
    $salida | ForEach-Object { Write-Host "  $_" }
    if ($salida -notcontains 'RAIZ-OK') { throw 'base-preparar.ps1 no terminó bien (salida arriba)' }

    Write-Paso 'sysprep'
    Invoke-Invitado $base $archivoClave ("Remove-Item C:\ProgramData\raiz -Recurse -Force; " +
      "& C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown /quiet /mode:vm /unattend:C:\Windows\System32\Sysprep\raiz-unattend.xml") 1800 | Out-Null
    try { Wait-Apagada $base 30 } catch {
      $err = Invoke-Invitado $base $archivoClave "Get-Content C:\Windows\System32\Sysprep\Panther\setuperr.log -Tail 15" 60
      throw "$($_.Exception.Message). setuperr.log: $($err -join ' | ')"
    }
  } finally {
    Remove-Item $archivoClave -ErrorAction SilentlyContinue
  }
  Write-Paso 'instantánea'
  Clear-Dvds $base
  Get-ChildItem $carpetaVm -Filter 'Unattended-*' -ErrorAction SilentlyContinue | Remove-Item -Force
  Invoke-Vbm snapshot $base take base --description "Windows Server 2025 $Tipo generalizado (sysprep), $(Get-Date -Format s)" | Out-Null
}

for ($intento = 1; ; $intento++) {
  try { New-Base; break } catch {
    $msg = $_.Exception.Message
    $png = if (Test-Encendida $base) { Save-Captura $base $Carpeta }
    Write-Warning "Intento ${intento}: $msg$(if ($png) { " (captura: $png)" })"
    Remove-VmCompleta $base $carpetaVm
    if ($msg -notlike 'TIEMPO:*' -or $intento -ge 2) { throw }
    Write-Paso 'reintento desde cero'
  }
}
Write-Host ("Base {0} lista en {1:hh\:mm\:ss}. Crea las VMs con crear-vm.ps1." -f $base, $total.Elapsed)
