# Funciones comunes de crear-base.ps1 y crear-vm.ps1 (#70). Se carga con:  . "$PSScriptRoot\comun.ps1"
$vbm = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$powershellInvitado = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
# El Administrador integrado (token completo, sin UAC). Su nombre depende del idioma de la imagen:
# "Administrador" en la ISO es-es. Wait-Invitado deja aquí el que sí entra.
$script:usuarioInvitado = 'Administrador'

# Las esperas que se agotan lanzan un error que empieza con TIEMPO: el que llama decide si reintenta.
function Stop-PorTiempo([string]$mensaje) { throw "TIEMPO: $mensaje" }

# VBoxManage escribe el progreso en stderr; en PS 5.1 no debe contar como error.
function Invoke-Vbm {
  $ErrorActionPreference = 'Continue'
  $salida = & $vbm @args 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage $($args[0]) $($args[1]) falló ($LASTEXITCODE): $($salida -join ' ')" }
  $salida
}
function Test-Vm([string]$vm) { [bool]((& $vbm list vms) -match "^`"$([regex]::Escape($vm))`" ") }
function Test-Encendida([string]$vm) { [bool]((& $vbm list runningvms) -match "^`"$([regex]::Escape($vm))`" ") }

# Tarjeta física para el adaptador puente: la que lleva la ruta por omisión con mejor métrica
# (ruta + interfaz), entre las que VirtualBox puede usar de puente y están encendidas. Así funciona
# desde vacío, sin copiarla de otra VM. Se descartan las virtuales (Hyper-V/WSL, VPN, Tailscale).
# Carpeta donde VirtualBox guarda las VMs nuevas ("Default machine folder"). Para mandar bases y
# clones a otro disco sin mover las existentes: VBoxManage setproperty machinefolder "D:\VirtualBox VMs"
function Get-CarpetaVms {
  foreach ($l in (& $vbm list systemproperties)) { if ("$l" -match '^Default machine folder:\s+(.+)$') { return $Matches[1].Trim() } }
  return (Join-Path $env:USERPROFILE 'VirtualBox VMs')
}

function Get-TarjetaPuente {
  $puentes = @{}; $nombre = $null
  foreach ($l in (& $vbm list bridgedifs)) {
    if ("$l" -match '^Name:\s+(.*)$') { $nombre = $Matches[1].Trim() }
    elseif ("$l" -match '^Status:\s+Up' -and $nombre) { $puentes[$nombre] = $true }
  }
  $rutas = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | ForEach-Object {
    $ip = Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
    $tarjeta = Get-NetAdapter -InterfaceIndex $_.ifIndex -ErrorAction SilentlyContinue
    if ($tarjeta -and $tarjeta.Status -eq 'Up' -and $puentes.ContainsKey($tarjeta.InterfaceDescription) -and
        $tarjeta.InterfaceDescription -notmatch 'Hyper-V|VirtualBox|Virtual|Loopback|VPN|TAP|Tailscale|WireGuard|ZeroTier') {
      [pscustomobject]@{ Tarjeta = $tarjeta.InterfaceDescription; Metrica = $_.RouteMetric + $ip.InterfaceMetric }
    }
  }
  $mejor = $rutas | Sort-Object Metrica | Select-Object -First 1
  if (-not $mejor) { throw 'No encontré una tarjeta física con salida a la red para el puente: conecta la laptop o usa -Puente <nombre> (VBoxManage list bridgedifs)' }
  $mejor.Tarjeta
}

function Get-Propiedad([string]$vm, [string]$ruta) {
  $ErrorActionPreference = 'Continue'
  foreach ($l in (& $vbm guestproperty get $vm $ruta 2>$null)) { if ("$l" -match '^Value: (.*)$') { return $Matches[1] } }
  return $null
}
# Datos y secretos para la VM por la API COM de VirtualBox, no por la línea de comandos (no se ven
# en la lista de procesos). TRANSIENT,RDONLYGUEST: viven en memoria, no en el .vbox ni en un disco.
function Set-Propiedades([string]$vm, [hashtable]$valores) {
  $vbox = New-Object -ComObject VirtualBox.VirtualBox
  $sesion = New-Object -ComObject VirtualBox.Session
  $vbox.FindMachine($vm).LockMachine($sesion, 1)   # 1 = Shared: la VM está encendida
  try {
    foreach ($k in $valores.Keys) {
      if ($valores[$k]) { $sesion.Machine.SetGuestProperty("/raiz/$k", $valores[$k], 'TRANSIENT,RDONLYGUEST') }
    }
  } finally { $sesion.UnlockMachine() }
}

# Contraseña temporal aleatoria (solo vive mientras se crea la VM)
function New-ClaveTemporal {
  'Rz' + -join ((1..16) | ForEach-Object { [char[]]'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789' | Get-Random }) + '#9'
}

# PowerShell dentro de la VM por las Guest Additions (guestcontrol). El código viaja en base64 para que
# no se pierdan las comillas; no debe llevar secretos (se vería en la lista de procesos del anfitrión).
# Devuelve la salida; quien llama busca su marca (p. ej. RAIZ-OK) para saber si terminó bien.
function Invoke-Invitado([string]$vm, [string]$archivoClave, [string]$codigo, [int]$segundos = 600) {
  $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($codigo))
  $ErrorActionPreference = 'Continue'
  & $vbm guestcontrol $vm run --username $script:usuarioInvitado --passwordfile $archivoClave --timeout ($segundos * 1000) `
    --wait-stdout --wait-stderr --exe $powershellInvitado `
    -- powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $b64 2>&1 | ForEach-Object { "$_" }
}
function Copy-AlInvitado([string]$vm, [string]$archivoClave, [string]$destino, [string[]]$archivos) {
  $ErrorActionPreference = 'Continue'
  & $vbm guestcontrol $vm mkdir --username $script:usuarioInvitado --passwordfile $archivoClave --parents $destino 2>&1 | Out-Null
  $salida = & $vbm guestcontrol $vm copyto --username $script:usuarioInvitado --passwordfile $archivoClave --target-directory "$destino\" @archivos 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) { throw "No pude copiar a la VM $vm ($LASTEXITCODE): $($salida -join ' ')" }
}

# Espera a que Windows acepte comandos por guestcontrol con el Administrador integrado.
# Con -Equipo, espera además a que Windows ya tenga ese nombre (el clon se renombra y reinicia).
# Con VirtualBox sobre Hyper-V (NEM, el caso de esta laptop) Windows se congela a veces al
# reiniciarse. Dos señales, y la que llegue primero provoca un reset desde VirtualBox:
#  - VBox.log escribe "TM: Giving up catch-up" (el reloj de la VM dejó de avanzar; ~5 min después
#    de congelarse, cada ~95 s);
#  - el disco no cambia en $minutosSinDisco.
# (Visto en las pruebas del #70 y en ben-cor-dc01/mail01, #31.)
function Wait-Invitado([string]$vm, [string]$archivoClave, [int]$minutos, [string]$disco, [string]$equipo = '', [int]$minutosSinDisco = 8, [int]$maxResets = 3) {
  $limite = (Get-Date).AddMinutes($minutos)
  $ultimoReset = Get-Date; $resets = 0
  $cfg = ((& $vbm showvminfo $vm --machinereadable) -match '^CfgFile=' -replace '^CfgFile="(.*)"$', '$1') -replace '\\\\', '\'
  $log = Join-Path (Split-Path $cfg) 'Logs\VBox.log'
  $vistos = @(Select-String -Path $log -Pattern 'Giving up catch-up' -ErrorAction SilentlyContinue).Count
  while ($true) {
    if (-not (Test-Encendida $vm)) { throw "La VM $vm se apagó sola" }
    foreach ($u in 'Administrador', 'Administrator') {
      $script:usuarioInvitado = $u
      $r = Invoke-Invitado $vm $archivoClave "'RAIZ-' + 'OK ' + `$env:COMPUTERNAME" 60
      if ($r -match "^RAIZ-OK $([regex]::Escape($equipo))") { return }
    }
    $motivo = $null
    # El clon ya se renombró y pide reset (raiz-clon.ps1): se le da tras unos segundos para que
    # Windows termine de cerrar la instalación. Las bases viejas se reinician solas (y se cuelgan).
    if ((Get-Propiedad $vm '/raiz/reiniciar') -eq 'si') {
      Start-Sleep 20
      Write-Host ("{0:HH:mm:ss} {1}: se renombró; reset pedido por la VM" -f (Get-Date), $vm)
      $ErrorActionPreference = 'Continue'; & $vbm guestproperty set $vm /raiz/reiniciar hecho 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
      Invoke-Vbm controlvm $vm reset | Out-Null
      $ultimoReset = Get-Date
      Start-Sleep 20; continue
    }
    $ahora = @(Select-String -Path $log -Pattern 'Giving up catch-up' -ErrorAction SilentlyContinue).Count
    if ($ahora -gt $vistos) { $motivo = 'el reloj de la VM no avanza (TM: Giving up catch-up)' }
    elseif ($disco) {
      $actividad = @((Get-Item $disco).LastWriteTime, $ultimoReset) | Sort-Object | Select-Object -Last 1
      if (((Get-Date) - $actividad).TotalMinutes -gt $minutosSinDisco) { $motivo = "sin escribir en disco $minutosSinDisco min" }
    }
    $vistos = $ahora
    if ($motivo -and $resets -lt $maxResets) {
      $resets++
      Write-Host ("{0:HH:mm:ss} {1}: congelada ({2}); reset {3}/{4}" -f (Get-Date), $vm, $motivo, $resets, $maxResets)
      Invoke-Vbm controlvm $vm reset | Out-Null
      $ultimoReset = Get-Date
    }
    if ((Get-Date) -gt $limite) { Stop-PorTiempo "$vm no aceptó comandos (Guest Additions) en $minutos min" }
    Start-Sleep 20
  }
}

function Wait-Apagada([string]$vm, [int]$minutos) {
  $limite = (Get-Date).AddMinutes($minutos)
  while (Test-Encendida $vm) {
    if ((Get-Date) -gt $limite) { Stop-PorTiempo "$vm no se apagó en $minutos min" }
    Start-Sleep 10
  }
}

# Captura de la pantalla de la VM (para saber dónde se atoró). Devuelve la ruta o $null.
function Save-Captura([string]$vm, [string]$carpeta) {
  $png = Join-Path $carpeta ("{0}-{1:yyyyMMdd-HHmmss}.png" -f $vm, (Get-Date))
  $ErrorActionPreference = 'Continue'
  & $vbm controlvm $vm screenshotpng $png 2>&1 | Out-Null
  if (Test-Path $png) { return $png } else { return $null }
}

# VirtualBox tarda unos segundos en soltar una VM recién apagada: antes de eso no deja cambiarle
# discos ni borrarla ("Failed to get a console object", VBOX_E_INVALID_OBJECT_STATE).
function Wait-Libre([string]$vm, [int]$segundos = 120) {
  $limite = (Get-Date).AddSeconds($segundos)
  while (((& $vbm showvminfo $vm --machinereadable 2>$null) -match '^SessionState="(?!Unlocked)')) {
    if ((Get-Date) -gt $limite) { throw "VirtualBox no soltó la VM $vm en $segundos s" }
    Start-Sleep 2
  }
}

# Apaga y borra una VM con sus discos y archivos (para el reintento y las bases).
function Remove-VmCompleta([string]$vm, [string]$carpetaVm) {
  $ErrorActionPreference = 'Continue'
  if (Test-Encendida $vm) { & $vbm controlvm $vm poweroff 2>&1 | Out-Null }
  if (Test-Vm $vm) {
    Wait-Libre $vm
    $aux = @(& $vbm list dvds) -match "^Location:.*\\$([regex]::Escape($vm))\\" -replace '^Location:\s+', ''
    # Con ventana, VirtualBoxVM.exe tarda unos segundos más en cerrar: se reintenta
    for ($i = 0; $i -lt 10 -and (Test-Vm $vm); $i++) { & $vbm unregistervm $vm --delete 2>&1 | Out-Null; if (Test-Vm $vm) { Start-Sleep 3 } }
    foreach ($a in $aux) { & $vbm closemedium dvd $a 2>&1 | Out-Null }
    if (Test-Vm $vm) { throw "No pude borrar la VM $vm" }
  }
  if ($carpetaVm -and (Test-Path $carpetaVm)) {
    for ($i = 0; $i -lt 15 -and (Test-Path $carpetaVm); $i++) {
      Remove-Item $carpetaVm -Recurse -Force -ErrorAction SilentlyContinue; if (Test-Path $carpetaVm) { Start-Sleep 2 }
    }
    if (Test-Path $carpetaVm) { throw "No pude borrar la carpeta $carpetaVm" }
  }
  $ErrorActionPreference = 'Stop'
}

# Saca los DVD (ISO, Guest Additions, respuestas) de una VM y olvida los auxiliares. Falla si queda alguno.
function Clear-Dvds([string]$vm) {
  Wait-Libre $vm
  $ErrorActionPreference = 'Continue'
  foreach ($l in (& $vbm showvminfo $vm --machinereadable 2>$null)) {
    if ($l -match '^"SATA-(\d+)-(\d+)"="(.+)"$' -and $Matches[1] -ne '0' -and $Matches[3] -ne 'emptydrive' -and $Matches[3] -ne 'none') {
      & $vbm storageattach $vm --storagectl SATA --port $Matches[1] --device $Matches[2] --type dvddrive --medium emptydrive --forceunmount 2>&1 | Out-Null
    }
  }
  foreach ($a in ((& $vbm list dvds) -match "^Location:.*\\$([regex]::Escape($vm))\\" -replace '^Location:\s+', '')) {
    & $vbm closemedium dvd $a 2>&1 | Out-Null
  }
  $ErrorActionPreference = 'Stop'
  $quedan = (& $vbm showvminfo $vm --machinereadable) -match '^"SATA-[1-9]\d*-\d+"="(?!emptydrive|none)'
  if ($quedan) { throw "No pude sacar los DVD de ${vm}: $($quedan -join ' ')" }
}

function Add-Tiempos([string]$carpeta, [string]$nombre, [string]$perfil, $t, [double]$total, [string]$estado) {
  $csv = Join-Path $carpeta 'tiempos.csv'
  if (-not (Test-Path $csv)) {
    [IO.File]::WriteAllText($csv, "fecha,nombre,perfil,crear_s,instalar_s,preparar_s,total_s,estado`n", (New-Object Text.UTF8Encoding $false))
  }
  $linea = '{0},{1},{2},{3},{4},{5},{6},{7}' -f (Get-Date -Format s), $nombre, $perfil, $t['crear'], $t['instalar'],
    $t['preparar'], [math]::Round($total), ($estado -replace '[,\r\n]', ' ')
  [IO.File]::AppendAllText($csv, "$linea`n", (New-Object Text.UTF8Encoding $false))
}
