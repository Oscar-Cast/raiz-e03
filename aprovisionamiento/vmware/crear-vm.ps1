<#
.SYNOPSIS
  Crea desde cero una VM de Abdel en VMware Workstation y la deja lista para Ansible, sin pasos a mano.
  Cumple la interfaz comun de las tres laptops (#80): misma llamada que aprovisionamiento/virtualbox/.

.DESCRIPTION
  crear-vm.ps1 -Nombre <host> [-Modo dev|lan] [-Prueba -Perfil <host>]
  1. crear     Escribe el .vmx y crea los discos (vmware-vdiskmanager) segun maquinas.psd1: adaptador 1
               NAT, adaptador 2 puente, SCSI en la ranura PCI 16 (pci-0000:00:10.0, la que espera el NAS).
  2. instalar  Arranca con la ISO desatendida (construir-isos.sh): Debian 13 o Proxmox VE se instalan
               solos y se apagan.
  3. preparar  Desconecta la ISO, enciende y pasa por guestinfo (vmrun writeVariable guestVar, solo en
               memoria) nombre, modo, IP de la ficha (de inventario/hosts.yml), usuarios de GitHub y, en
               dev, la llave de Tailscale. Dentro, raiz-primer-arranque ejecuta scripts/preparar-vm-debian.sh
               con MODO e IP_FICHA, responde en guestinfo.raiz.estado y publica la huella SSH.
  4. tiempos   Una linea en <Carpeta>\tiempos.csv (mismo formato que VirtualBox).
  Codigo de salida 0 solo si la VM quedo preparada. No toca VMs existentes.
  Necesita la sesion de escritorio: por SSH (orquestador, #72) se llama con lanzar-remoto.ps1.

  Secretos solo por variable de entorno: TS_AUTHKEY (reutilizable, tag:raiz, caducidad corta; solo
  -Modo dev). Se borra de guestinfo aunque el script falle o se interrumpa.

  -Prueba: nombre fuera del inventario (p. ej. ben-hua-nas99) con el tamano de -Perfil; sin IP de la
  ficha, Tailscale ni llaves. Responde con discos, tarjetas y cual seria la tarjeta puente.

.EXAMPLE
  $env:TS_AUTHKEY = '<SECRETO>'
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\vmware\crear-vm.ps1 -Nombre ben-coa-nas01
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\vmware\crear-vm.ps1 -Nombre ben-hua-nas99 -Perfil ben-coa-nas01 -Prueba
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')]
  [string]$Nombre,
  [string]$Perfil,
  [switch]$Prueba,
  [ValidateSet('dev', 'lan')][string]$Modo = 'dev',
  [string[]]$UsuariosGitHub,          # opcional: por omision, los de maquinas.psd1
  [string]$RedPuente,                 # opcional: p. ej. VMnet0; por omision, puente automatico
  [string]$Carpeta = (Join-Path $env:USERPROFILE 'Documents\Virtual Machines\raiz'),
  [string]$Isos = (Join-Path $env:USERPROFILE 'Documents\Virtual Machines\isos-raiz'),
  [int]$MinutosInstalacion = 60,
  [int]$MinutosPreparacion = 30
)
$ErrorActionPreference = 'Stop'
# Sin escritorio (SSH), `vmrun start ... gui` no regresa mientras la VM este encendida: el segundo
# arranque se quedaria esperando para siempre y la VM nunca recibiria sus datos (prueba del 11-dic).
if (-not [Environment]::UserInteractive) {
  throw 'Esta sesion no tiene escritorio (SSH). Usa lanzar-remoto.ps1 con los mismos parametros: corre crear-vm.ps1 en la sesion de escritorio.'
}
# lanzar-remoto.ps1 los pasa separados por comas (powershell -File no recibe arreglos)
if ($UsuariosGitHub) { $UsuariosGitHub = @($UsuariosGitHub -split '[,\s]+' | Where-Object { $_ }) }
$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).ProviderPath
$marca = 'creada-por-crear-vm.txt'   # destruir-vm.ps1 solo borra carpetas con esta marca

$ws = Join-Path $env:ProgramFiles 'VMware\VMware Workstation'
if (-not (Test-Path "$ws\vmrun.exe")) { $ws = Join-Path ${env:ProgramFiles(x86)} 'VMware\VMware Workstation' }
$vmrun = Join-Path $ws 'vmrun.exe'
$vdisk = Join-Path $ws 'vmware-vdiskmanager.exe'
if (-not (Test-Path $vmrun)) { throw "No encontre VMware Workstation (vmrun.exe)" }

# Programas externos: en PS 5.1, su stderr con 'Stop' detiene el script. Aqui se capturan como texto.
function Invoke-Nativo([string]$Exe, [string[]]$Argumentos) {
  $ErrorActionPreference = 'Continue'
  $salida = & $Exe @Argumentos 2>&1 | ForEach-Object { "$_" }
  [pscustomobject]@{ Codigo = $LASTEXITCODE; Salida = ($salida -join "`n") }
}
function Invoke-Vmrun {
  $r = Invoke-Nativo $vmrun (@('-T', 'ws') + $args)
  if ($r.Codigo -ne 0) { throw "vmrun $($args[0]) fallo ($($r.Codigo)): $($r.Salida)" }
  $r.Salida
}
function Test-Encendida([string]$Vmx) { @((Invoke-Nativo $vmrun @('-T', 'ws', 'list')).Salida -split "`n") -contains $Vmx }
# `vmrun start ... gui` no siempre regresa: en una tarea programada (lanzar-remoto.ps1) o sin
# escritorio se queda mientras la VM este encendida, y cuando la VM se apaga al terminar la
# instalacion se lleva la consola compartida (0xC000013A) y con ella este script (prueba del 11-dic).
# Por eso corre desacoplado, en su propia consola, y aqui solo se espera a que la VM aparezca en
# `vmrun list`; no se espera a que vmrun termine.
function Start-Vm([string]$Vmx) {
  $salida = Join-Path $env:TEMP ("vmrun-start-{0}.txt" -f [guid]::NewGuid().ToString('N'))
  $p = Start-Process -FilePath $vmrun -ArgumentList ('-T ws start "{0}" gui' -f $Vmx) -WindowStyle Hidden `
    -PassThru -RedirectStandardOutput $salida
  [void]$p.Handle   # PS 5.1: sin tomar el handle, ExitCode queda vacio al terminar
  $limite = (Get-Date).AddMinutes(3)
  while (-not (Test-Encendida $Vmx)) {
    if ($p.HasExited -and $p.ExitCode -ne 0) {
      throw "vmrun start fallo ($($p.ExitCode)): $(Get-Content -Raw $salida -ErrorAction SilentlyContinue)"
    }
    if ((Get-Date) -gt $limite) { throw "La VM no encendio en 3 min ($Vmx)" }
    Start-Sleep -Seconds 2
  }
  Remove-Item $salida -Force -ErrorAction SilentlyContinue   # si vmrun sigue vivo esta abierto: se queda en %TEMP%
}
function Read-Guest([string]$Vmx, [string]$Clave) {
  $r = Invoke-Nativo $vmrun @('-T', 'ws', 'readVariable', $Vmx, 'guestVar', "raiz.$Clave")
  if ($r.Codigo -eq 0) { $r.Salida.Trim() } else { '' }
}
function Write-Utf8([string]$Ruta, [string[]]$Lineas) {
  [IO.File]::WriteAllText($Ruta, (($Lineas -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
}

# --- Datos y comprobaciones previas -----------------------------------------------------------
$inventario = Get-Content -Raw -Encoding UTF8 (Join-Path $raiz 'inventario\hosts.yml')
function Get-IpFicha([string]$h) {
  $m = [regex]::Match($inventario, "(?m)^\s*$([regex]::Escape($h)):\s*\{\s*ip_ficha:\s*([0-9.]+)")
  if ($m.Success) { $m.Groups[1].Value } else { $null }
}
$maquinas = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'maquinas.psd1')
if (-not $Perfil) { $Perfil = $Nombre }
$m = $maquinas[$Perfil]
if (-not $m) { throw "No hay perfil '$Perfil' en maquinas.psd1 ($($maquinas.Keys -join ', '))" }

$authkey = ''
if ($Prueba) {
  if (Get-IpFicha $Nombre) { throw "En -Prueba usa un nombre fuera del inventario (p. ej. ben-hua-nas99), no $Nombre" }
  $modoVm = 'prueba'; $ip = ''
} else {
  if ($Nombre -ne $Perfil) { throw '-Perfil solo se usa con -Prueba' }
  $ip = Get-IpFicha $Nombre
  if (-not $ip) { throw "No encontre ip_ficha de $Nombre en inventario/hosts.yml" }
  $modoVm = $Modo
  if (-not $UsuariosGitHub) { $UsuariosGitHub = $m.GitHub }
  if (-not $UsuariosGitHub) { throw "No hay usuarios de GitHub (maquinas.psd1 o -UsuariosGitHub)" }
  foreach ($u in $UsuariosGitHub) { if ($u -notmatch '^[A-Za-z0-9-]+$') { throw "Usuario de GitHub no valido: '$u'" } }
  if ($Modo -eq 'dev') {
    $authkey = "$env:TS_AUTHKEY"
    if (-not $authkey) { throw 'Falta $env:TS_AUTHKEY (reutilizable, tag:raiz, caducidad corta)' }
    if ($authkey -notlike 'tskey-*') { throw 'TS_AUTHKEY debe empezar con tskey-' }
  }
}
$iso = if ($m.Tipo -eq 'proxmox') { Join-Path $Isos 'proxmox-raiz-vmware.iso' } else { Join-Path $Isos 'debian-13-raiz-vmware.iso' }
if (-not (Test-Path $iso)) { throw "No existe $iso. Construyela con aprovisionamiento/vmware/construir-isos.sh" }

$dir = Join-Path $Carpeta $Nombre
$vmx = Join-Path $dir "$Nombre.vmx"
if (Test-Path $vmx) { throw "Ya existe $vmx; no la toco." }
$otra = @((Invoke-Nativo $vmrun @('-T', 'ws', 'list')).Salida -split "`n") | Where-Object { $_ -like "*\$Nombre.vmx" }
if ($otra -and -not $Prueba) { throw "Hay otra VM $Nombre encendida ($otra). Apagala antes: chocarian en Tailscale y en la IP de la ficha." }

$tiempos = [ordered]@{ crear = 0; instalar = 0; preparar = 0 }
$reloj = [Diagnostics.Stopwatch]::StartNew()
$total = [Diagnostics.Stopwatch]::StartNew()
function Set-Fase([string]$Fase) {
  $tiempos[$Fase] = [math]::Round($reloj.Elapsed.TotalSeconds)
  Write-Host ("    {0}: {1:mm\:ss}" -f $Fase, $reloj.Elapsed)
  $reloj.Restart()
}

$estado = 'error'
$llaveEnGuest = $false
try {
  # --- 1. Discos y .vmx -----------------------------------------------------------------------
  Write-Host "==> $Nombre ($Perfil, $($m.Tipo), modo $modoVm) en $dir"
  New-Item -ItemType Directory -Force $dir | Out-Null
  Write-Utf8 (Join-Path $dir $marca) @("Creada por aprovisionamiento/vmware/crear-vm.ps1 el $(Get-Date -Format s)")
  $discos = @("$Nombre.vmdk")
  $tamanos = @($m.DiscoGB) + @($m.Extras)
  for ($i = 1; $i -lt $tamanos.Count; $i++) { $discos += "$Nombre-extra$i.vmdk" }
  for ($i = 0; $i -lt $discos.Count; $i++) {
    $r = Invoke-Nativo $vdisk @('-c', '-s', "$($tamanos[$i])GB", '-a', 'lsilogic', '-t', '0', (Join-Path $dir $discos[$i]))
    if ($r.Codigo -ne 0) { throw "vmware-vdiskmanager fallo con $($discos[$i]): $($r.Salida)" }
  }

  $puente = if ($RedPuente) { @('ethernet1.connectionType = "custom"', "ethernet1.vnet = `"$RedPuente`"") } else { @('ethernet1.connectionType = "bridged"') }
  $lineas = @(
    '.encoding = "UTF-8"', 'config.version = "8"', 'virtualHW.version = "21"',
    'virtualHW.productCompatibility = "hosted"',
    "displayName = `"$Nombre`"", 'guestOS = "debian13-64"', 'firmware = "efi"',
    "numvcpus = `"$($m.Cpus)`"", "cpuid.coresPerSocket = `"$($m.Cpus)`"", "memsize = `"$($m.MemoriaMB)`"",
    # Puentes PCIe como los que agrega la interfaz de VMware: las ranuras 160 y 192 de las NICs
    # cuelgan de pciBridge5 y pciBridge6; sin ellos la VM no enciende ("no hay ranura PCIe")
    'pciBridge0.present = "TRUE"', 'pciBridge0.pciSlotNumber = "17"'
  )
  for ($b = 4; $b -le 7; $b++) {
    $lineas += "pciBridge$b.present = `"TRUE`"", "pciBridge$b.virtualDev = `"pcieRootPort`"",
               "pciBridge$b.functions = `"8`"", "pciBridge$b.pciSlotNumber = `"$(17 + $b)`""
  }
  # El disco de sistema es scsi0:0 (el preseed y answer.toml instalan en sda); los extras, 0:1 en adelante
  $lineas += @('scsi0.present = "TRUE"', 'scsi0.virtualDev = "lsilogic"', 'scsi0.pciSlotNumber = "16"')
  for ($i = 0; $i -lt $discos.Count; $i++) {
    $lineas += "scsi0:$i.present = `"TRUE`"", "scsi0:$i.fileName = `"$($discos[$i])`""
  }
  $lineas += @(
    'sata0.present = "TRUE"', 'sata0.pciSlotNumber = "34"',
    'sata0:1.present = "TRUE"', 'sata0:1.deviceType = "cdrom-image"',
    "sata0:1.fileName = `"$iso`"", 'sata0:1.startConnected = "TRUE"',
    'ethernet0.present = "TRUE"', 'ethernet0.connectionType = "nat"', 'ethernet0.virtualDev = "vmxnet3"',
    'ethernet0.addressType = "generated"', 'ethernet0.startConnected = "TRUE"', 'ethernet0.pciSlotNumber = "160"',
    'ethernet1.present = "TRUE"') + $puente + @(
    'ethernet1.virtualDev = "vmxnet3"',
    'ethernet1.addressType = "generated"', 'ethernet1.startConnected = "TRUE"', 'ethernet1.pciSlotNumber = "192"',
    'tools.syncTime = "TRUE"'
  )
  Write-Utf8 $vmx $lineas
  Set-Fase 'crear'

  # --- 2. Instalacion desatendida (se apaga sola al terminar) ---------------------------------
  Write-Host "==> Instalando desde $(Split-Path -Leaf $iso) (la ventana de VMware muestra el avance)"
  Start-Vm $vmx
  $limite = (Get-Date).AddMinutes($MinutosInstalacion)
  do {
    Start-Sleep -Seconds 15
    if ((Get-Date) -gt $limite) { throw "La instalacion no termino en $MinutosInstalacion min; revisa la ventana de $Nombre" }
  } while (Test-Encendida $vmx)
  Set-Fase 'instalar'

  # Sin la ISO conectada: si no, el menu automatico volveria a instalar encima
  Write-Utf8 $vmx ((Get-Content $vmx) -replace '^sata0:1\.startConnected = .*$', 'sata0:1.startConnected = "FALSE"')

  # --- 3. Primer arranque y preparacion ------------------------------------------------------
  Write-Host "==> Primer arranque y preparacion (usuario ansible, IP de la ficha, Tailscale)"
  Start-Vm $vmx
  Invoke-Vmrun writeVariable $vmx guestVar raiz.modo $modoVm | Out-Null
  if (-not $Prueba) {
    Invoke-Vmrun writeVariable $vmx guestVar raiz.ip $ip | Out-Null
    Invoke-Vmrun writeVariable $vmx guestVar raiz.github ($UsuariosGitHub -join ' ') | Out-Null
    if ($authkey) { $llaveEnGuest = $true; Invoke-Vmrun writeVariable $vmx guestVar raiz.authkey $authkey | Out-Null }
  }
  Invoke-Vmrun writeVariable $vmx guestVar raiz.host $Nombre | Out-Null   # al final: la VM empieza al verlo
  $limite = (Get-Date).AddMinutes($MinutosPreparacion)
  $visto = ''
  do {
    Start-Sleep -Seconds 10
    $nuevo = Read-Guest $vmx 'estado'
    if ($nuevo -and $nuevo -ne $visto) { Write-Host "    estado: $nuevo"; $visto = $nuevo }
    if ((Get-Date) -gt $limite) { break }
  } until ($visto -match '^(listo|prueba|error)')
  Set-Fase 'preparar'
  $estado = if ($visto) { $visto } else { 'error sin-respuesta' }
  $huella = Read-Guest $vmx 'huella'
} finally {
  # La llave no se queda en guestinfo aunque algo falle o se interrumpa (Ctrl+C)
  if ($llaveEnGuest) {
    try { Invoke-Vmrun writeVariable $vmx guestVar raiz.authkey '-' | Out-Null } catch { Write-Warning "No pude borrar raiz.authkey de guestinfo: $_" }
  }
  $authkey = $null
  if (Test-Path $Carpeta) {
    $csv = Join-Path $Carpeta 'tiempos.csv'
    if (-not (Test-Path $csv)) { Write-Utf8 $csv @('fecha,nombre,perfil,crear_s,instalar_s,preparar_s,total_s,estado') }
    $linea = '{0},{1},{2},{3},{4},{5},{6},{7}' -f (Get-Date -Format s), $Nombre, $Perfil, $tiempos['crear'],
      $tiempos['instalar'], $tiempos['preparar'], [math]::Round($total.Elapsed.TotalSeconds), ($estado -replace '[,\r\n]', ' ')
    [IO.File]::AppendAllText($csv, "$linea`n", (New-Object Text.UTF8Encoding $false))
  }
}

if ($estado -notmatch '^(listo|prueba)') {
  throw "La preparacion no termino (estado: '$estado'). Dentro de la VM: /var/log/raiz-primer-arranque.log"
}
Write-Host ""
Write-Host ("Listo: {0} en {1:hh\:mm\:ss} ({2}). Tiempos en {3}" -f $Nombre, $total.Elapsed, $estado, (Join-Path $Carpeta 'tiempos.csv'))
if ($huella) { Write-Host "Huella SSH (comparala con la que vea hq-xal-ctl01): $huella" }
if (-not $Prueba) {
  Write-Host "Siguiente (desde ctl01): ssh-keygen -R $Nombre; ssh ansible@$Nombre true; make probar LIMITE=$Nombre"
}
