<#
.SYNOPSIS
  Crea y prepara, sin entrar a ella, una VM Windows Server 2025 de esta laptop (VirtualBox) (#70).
  Cumple la interfaz común de las tres laptops (#80): misma llamada que aprovisionamiento/virtualbox/
  y aprovisionamiento/vmware/.

.DESCRIPTION
  crear-vm.ps1 -Nombre <host> [-Prueba -Perfil <host>]
  Parte de la imagen base generalizada (crear-base.ps1: raiz-base-ws2025-core o -gui, según
  "Escritorio" en maquinas.psd1), en vez de instalar desde la ISO cada vez:
    1. crear     clon enlazado de la instantánea "base"; CPU y RAM de maquinas.psd1, adaptador 1 NAT
                 (SSH en 127.0.0.1:<PuertoSsh>) y adaptador 2 Puente.
    2. instalar  primer arranque (especialización de sysprep). raiz-clon.ps1 (en la base) toma de las
                 guest properties el nombre y una contraseña temporal aleatoria del Administrador,
                 renombra y reinicia; termina cuando acepta comandos por las Guest Additions.
    3. preparar  copia preparar-dentro.ps1 y scripts/preparar-vm-windows.ps1 y los corre como SYSTEM:
                 contraseña de "ansible", OpenSSH con las llaves de maquinas.psd1, IP de la ficha de
                 inventario/hosts.yml en el adaptador Puente y, en -Modo dev, Tailscale con tag:raiz.
                 Listo de verdad = sshd contesta por la NAT con la huella que reportó la VM.
    4. tiempos   agrega una línea a <Carpeta>\tiempos.csv (mismo formato que VMware y Debian).
  Cada espera tiene límite de tiempo. Si se agota: captura de pantalla (<Carpeta>\<nombre>-<fecha>.png),
  borra el clon (es enlazado: segundos) y reintenta una vez; si vuelve a fallar sale con código ≠ 0 y
  estado "tiempo_agotado" en tiempos.csv.
  Código de salida 0 solo si la VM quedó preparada (en dev: en la tailnet con su nombre, sin -1).

  Secretos, solo por variables de entorno (sin preguntas, para que crear-todo.ps1 lo pueda llamar):
    RAIZ_WIN_ANSIBLE_PASSWORD  contraseña del usuario local "ansible" (= vault_win_ansible_password)
    TS_AUTHKEY                 authkey reutilizable con tag:raiz (solo -Modo dev)
  Viajan a la VM como guest properties TRANSIENT,RDONLYGUEST (en memoria: no quedan en el .vbox,
  en un CD ni en el disco) y se borran al terminar.

  Si la VM ya existe, no la toca y termina con error.

  -Prueba: nombre fuera del inventario (p. ej. ben-hua-dc99) con el tamaño de -Perfil; sin IP de
  la ficha, sin Tailscale y sin secretos, en el puerto 2298. Bórrala al terminar
  (VBoxManage unregistervm <nombre> --delete).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-vm.ps1 -Nombre ben-hua-dc99 -Prueba -Perfil ben-cor-dc01
.EXAMPLE
  # con RAIZ_WIN_ANSIBLE_PASSWORD y TS_AUTHKEY ya puestas en el entorno
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-vm.ps1 -Nombre ben-cor-dc01
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidatePattern('^ben-(cor|hua)-(dc|mail|srv)[0-9]{2}$')]
  [string]$Nombre,
  [string]$Perfil,
  [switch]$Prueba,
  [ValidateSet('dev', 'lan')][string]$Modo = 'dev',
  [string]$Puente,
  [string]$Carpeta = (Join-Path $env:USERPROFILE 'VirtualBox VMs'),
  [int]$MinutosArranque = 25,
  [int]$MinutosPreparar = 15,
  [int]$MinutosSsh = 5,
  [int]$PuertoPrueba = 2298,
  # Con ventana: sin ella (headless), Windows 11 frena el proceso de la VM para ahorrar energía y
  # Windows invitado se congela (reloj detenido, "TM: Giving up catch-up"; pruebas del #70).
  [ValidateSet('gui', 'headless')][string]$Ventana = 'gui'
)
$ErrorActionPreference = 'Stop'
$raiz = Resolve-Path (Join-Path $PSScriptRoot '..\..')
. (Join-Path $PSScriptRoot 'comun.ps1')

# --- Datos ---
$inventario = Get-Content -Raw -Encoding UTF8 (Join-Path $raiz 'inventario\hosts.yml')
function Get-IpFicha([string]$h) {
  $r = [regex]::Match($inventario, "(?m)^\s*$([regex]::Escape($h)):\s*\{\s*ip_ficha:\s*([0-9.]+)")
  if ($r.Success) { return $r.Groups[1].Value } else { return $null }
}
$maquinas = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'maquinas.psd1')
if (-not $Perfil) { $Perfil = $Nombre }
$m = $maquinas[$Perfil]
if (-not $m) { throw "No hay perfil '$Perfil' en maquinas.psd1 ($($maquinas.Keys -join ', '))" }

if ($Prueba) {
  if (Get-IpFicha $Nombre) { throw "En -Prueba usa un nombre fuera del inventario (p. ej. ben-hua-dc99), no $Nombre" }
  $puerto = $PuertoPrueba; $modoVm = 'prueba'; $ip = ''
  $contrasena = ''; $authkey = ''
} else {
  if ($Nombre -ne $Perfil) { throw '-Perfil solo se usa con -Prueba' }
  $ip = Get-IpFicha $Nombre
  if (-not $ip) { throw "No encontré ip_ficha de $Nombre en inventario/hosts.yml" }
  $puerto = $m.PuertoSsh; $modoVm = $Modo
  $contrasena = "$env:RAIZ_WIN_ANSIBLE_PASSWORD"
  if (-not $contrasena) { throw 'Falta $env:RAIZ_WIN_ANSIBLE_PASSWORD (= vault_win_ansible_password)' }
  $authkey = ''
  if ($modoVm -eq 'dev') {
    $authkey = "$env:TS_AUTHKEY"
    if ($authkey -notlike 'tskey-*') { throw 'Falta $env:TS_AUTHKEY (reutilizable, tag:raiz; empieza con tskey-)' }
  }
}

if (Test-Vm $Nombre) { throw "Ya existe la VM $Nombre; no la toco." }
$carpetaVm = Join-Path $Carpeta $Nombre
if (Test-Path $carpetaVm) { throw "Ya existe la carpeta $carpetaVm (restos de otra VM); no la toco." }
$tipo = if ($m.Escritorio) { 'gui' } else { 'core' }
$base = "raiz-base-ws2025-$tipo"
if (-not (Test-Vm $base) -or -not ((& $vbm showvminfo $base --machinereadable) -match '^SnapshotName[-0-9]*="base"$')) {
  throw "Falta la imagen base $base con su instantánea 'base': créala con crear-base.ps1 -Tipo $tipo"
}
if ((& $vbm showvminfo $base --machinereadable) -match '^"SATA-[1-9]\d*-\d+"="(?!emptydrive|none)') {
  throw "La base $base quedó con un DVD puesto (los clones no arrancarían): rehazla con crear-base.ps1 -Tipo $tipo -Reconstruir"
}
if (-not $Puente) {
  # La misma tarjeta que usa la otra Windows de esta laptop
  foreach ($otra in 'ben-cor-dc01', 'ben-cor-mail01') {
    $Puente = ((& $vbm showvminfo $otra --machinereadable 2>$null) | Select-String '^bridgeadapter2="(.*)"').Matches.Groups[1].Value
    if ($Puente) { break }
  }
  if (-not $Puente) { throw 'No pude deducir la tarjeta puente de las otras VMs; usa -Puente <nombre>' }
}

$tiempos = @{ crear = 0; instalar = 0; preparar = 0 }
$total = [Diagnostics.Stopwatch]::StartNew()
function Set-Fase([string]$fase, [scriptblock]$bloque) {
  Write-Host ("{0:HH:mm:ss} {1}: {2}" -f (Get-Date), $Nombre, $fase)
  $reloj = [Diagnostics.Stopwatch]::StartNew()
  try { & $bloque } finally { $tiempos[$fase] += [math]::Round($reloj.Elapsed.TotalSeconds) }
}
$archivoClave = Join-Path $env:TEMP "raiz-$Nombre-clave.txt"

function Wait-Estado([string[]]$esperados, [int]$minutos) {
  $limite = (Get-Date).AddMinutes($minutos)
  while ($true) {
    $e = Get-Propiedad $Nombre '/raiz/estado'
    if ($e -match '^error') { throw "La VM respondió: $e (registro: C:\ProgramData\raiz\preparar.log)" }
    foreach ($x in $esperados) { if ($e -like "$x*") { return $e } }
    if (-not (Test-Encendida $Nombre)) { throw "La VM $Nombre se apagó sin terminar" }
    if ((Get-Date) -gt $limite) { Stop-PorTiempo "sin respuesta '$($esperados -join '|')' de $Nombre en $minutos min (estado: '$e')" }
    Start-Sleep 10
  }
}

function New-Clon {
  $temporal = New-ClaveTemporal
  [IO.File]::WriteAllText($archivoClave, $temporal)
  Set-Fase 'crear' {
    Invoke-Vbm clonevm $base --snapshot base --options link --name $Nombre --basefolder $Carpeta --register | Out-Null
    Invoke-Vbm modifyvm $Nombre --cpus $m.Cpus --memory $m.MemoriaMB `
      --nic1 nat --nic-type1 82540EM --nat-pf1 "ssh,tcp,127.0.0.1,$puerto,,22" `
      --nic2 bridged --nic-type2 82540EM --bridge-adapter2 $Puente | Out-Null
  }
  Set-Fase 'instalar' {
    Invoke-Vbm startvm $Nombre --type $Ventana | Out-Null
    # Datos y secretos para raiz-clon.ps1 (primer arranque) y preparar-dentro.ps1
    Set-Propiedades $Nombre @{ admin = $temporal; modo = $modoVm; nombre = $Nombre; github = ($m.GitHub -join ' '); ip = $ip; contrasena = $contrasena; authkey = $authkey }
    Wait-Invitado $Nombre $archivoClave $MinutosArranque (Get-ChildItem $carpetaVm -Recurse -Filter '*.vdi' | Select-Object -First 1 -ExpandProperty FullName) $Nombre.ToUpper()
  }
  Set-Fase 'preparar' {
    Copy-AlInvitado $Nombre $archivoClave 'C:\ProgramData\raiz' @(
      (Join-Path $PSScriptRoot 'preparar-dentro.ps1'), (Join-Path $raiz 'scripts\preparar-vm-windows.ps1'))
    # Como SYSTEM en una tarea: no depende de la sesión de guestcontrol (que muere al volver)
    $salida = Invoke-Invitado $Nombre $archivoClave (@'
$d = 'C:\ProgramData\raiz'
icacls.exe $d /inheritance:r /grant '*S-1-5-18:(OI)(CI)F' /grant '*S-1-5-32-544:(OI)(CI)F' | Out-Null
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File $d\preparar-dentro.ps1"
Register-ScheduledTask -TaskName 'RAIZ preparar' -Action $a -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
Start-ScheduledTask -TaskName 'RAIZ preparar'
'RAIZ-' + 'OK'
'@) 120
    if ($salida -notcontains 'RAIZ-OK') { throw "No pude lanzar la preparación: $($salida -join ' ')" }
    $script:estadoVm = Wait-Estado @('listo', 'prueba') $MinutosPreparar
    # Listo de verdad = sshd contesta por la NAT con la misma huella que reportó la VM (sin credenciales)
    $huella = Get-Propiedad $Nombre '/raiz/huella'
    $limite = (Get-Date).AddMinutes($MinutosSsh)
    do {
      $ErrorActionPreference = 'Continue'
      $escaneo = & "$env:WINDIR\System32\OpenSSH\ssh-keyscan.exe" -T 10 -t ed25519 -p $puerto 127.0.0.1 2>$null
      $ErrorActionPreference = 'Stop'
      if ($escaneo) { break }
      if ((Get-Date) -gt $limite) { Stop-PorTiempo "sshd de $Nombre no contesta en 127.0.0.1:$puerto en $MinutosSsh min" }
      Start-Sleep 10
    } while ($true)
    $tmp = [IO.Path]::GetTempFileName(); Set-Content $tmp $escaneo -Encoding ascii
    $vista = (& "$env:WINDIR\System32\OpenSSH\ssh-keygen.exe" -lf $tmp) -split ' ' | Select-Object -Index 1
    Remove-Item $tmp
    if ($huella -notmatch [regex]::Escape($vista)) { throw "La huella de 127.0.0.1:$puerto ($vista) no es la que reportó la VM ($huella)" }
  }
  # Fuera los secretos de la VM
  $ErrorActionPreference = 'Continue'
  foreach ($k in 'admin', 'contrasena', 'authkey') { & $vbm guestproperty unset $Nombre "/raiz/$k" 2>&1 | Out-Null }
  $ErrorActionPreference = 'Stop'
}

$estado = 'error'
try {
  for ($intento = 1; ; $intento++) {
    try { New-Clon; $estado = $script:estadoVm; break } catch {
      $msg = $_.Exception.Message
      $png = if (Test-Encendida $Nombre) { Save-Captura $Nombre $Carpeta }
      Write-Warning "Intento ${intento}: $msg$(if ($png) { " (captura: $png)" })"
      if ((Test-Encendida $Nombre) -and (Test-Path $archivoClave)) {
        Invoke-Invitado $Nombre $archivoClave "Get-Content C:\ProgramData\raiz\preparar.log -Tail 25 -ErrorAction SilentlyContinue" 60 |
          ForEach-Object { Write-Host "  VM| $_" }
      }
      # Clon enlazado: borrarlo cuesta segundos y se lleva la contraseña temporal
      Remove-VmCompleta $Nombre $carpetaVm
      if ($msg -like 'TIEMPO:*') {
        if ($intento -lt 2) { Write-Host ("{0:HH:mm:ss} {1}: reintento" -f (Get-Date), $Nombre); continue }
        $estado = "tiempo_agotado $($msg -replace '^TIEMPO: ')"
      } else { $estado = "error $msg" }
      throw
    }
  }
  Write-Host "Huella SSH (compárala con la que vea hq-xal-ctl01): $(Get-Propiedad $Nombre '/raiz/huella')"
} finally {
  Remove-Item $archivoClave -ErrorAction SilentlyContinue
  $contrasena = $null; $authkey = $null
  Add-Tiempos $Carpeta $Nombre $Perfil $tiempos $total.Elapsed.TotalSeconds $estado
}
Write-Host ("Listo: {0} en {1:hh\:mm\:ss} ({2}). Tiempos en {3}" -f $Nombre, $total.Elapsed, $estado, (Join-Path $Carpeta 'tiempos.csv'))
if ($Prueba) { Write-Host "Prueba: borra la VM al terminar con  VBoxManage unregistervm $Nombre --delete" }
