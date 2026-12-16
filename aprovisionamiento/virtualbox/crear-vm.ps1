<#
.SYNOPSIS
  Crea y prepara, sin entrar a ella, una VM Debian de esta laptop (VirtualBox) (#69).
  Cumple la interfaz común de las tres laptops (#80): misma llamada que aprovisionamiento/vmware/.

.DESCRIPTION
  crear-vm.ps1 -Nombre <host> [-Prueba -Perfil <host>]
    1. crear     crear-vm-debian.ps1: VM con adaptador 1 NAT (SSH en 127.0.0.1:<PuertoSsh>) y
                 adaptador 2 Puente; arranca la instalación desatendida.
    2. instalar  espera a que responda por SSH (la instalación terminó y reinició).
    3. preparar  copia scripts/preparar-vm-debian.sh y lo ejecuta con sudo: usuario "ansible" con
                 las llaves de maquinas.psd1, IP de la ficha (de inventario/hosts.yml) en el
                 adaptador puente y, en -Modo dev, Tailscale con tag:raiz.
    4. tiempos   agrega una línea a <Carpeta>\tiempos.csv (mismo formato que VMware).
  Código de salida 0 solo si la VM quedó preparada.

  Secretos, solo por variables de entorno (sin preguntas, para que make crear lo pueda llamar):
    RAIZ_VM_CONTRASENA  contraseña del usuario de la VM (instalación y sudo)
    TS_AUTHKEY          authkey reutilizable con tag:raiz (solo -Modo dev)
  Viajan a la VM por la entrada estándar de ssh: no quedan en la línea de comandos ni en disco.

  Si la VM ya existe, no la toca y termina con error. -SoloPreparar repite solo la preparación
  sobre una VM existente (sirve para probar sin recrear).

  -Prueba: nombre fuera del inventario (p. ej. ben-hua-mon99) con el tamaño de -Perfil; sin IP de
  la ficha ni Tailscale, en el puerto 2299. Bórrala al terminar (VBoxManage unregistervm --delete).

.EXAMPLE
  $env:RAIZ_VM_CONTRASENA = Read-Host 'Contraseña'; $env:TS_AUTHKEY = Read-Host 'Authkey'
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\virtualbox\crear-vm.ps1 -Nombre hq-xal-mon01
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\virtualbox\crear-vm.ps1 -Nombre ben-hua-mon99 -Prueba -Perfil hq-xal-mon01
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')]
  [string]$Nombre,
  [string]$Perfil,
  [switch]$Prueba,
  [switch]$SoloPreparar,
  [ValidateSet('dev', 'lan')][string]$Modo = 'dev',
  [string]$Iso,
  [string]$Puente,
  [string]$Usuario = 'cosa',
  [string]$UsuarioGitHub = 'Oscar-Cast',
  [string]$Carpeta = (Join-Path $env:USERPROFILE 'VirtualBox VMs'),
  [int]$MinutosInstalacion = 40,
  [int]$PuertoPrueba = 2299
)
$ErrorActionPreference = 'Stop'
$raiz = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$vbm = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'

# Llamadas a programas externos: en PS 5.1, 2>$null con 'Stop' detiene el script.
function Invoke-Nativo([scriptblock]$bloque) { $ErrorActionPreference = 'Continue'; & $bloque }

function Test-Ssh([int]$puerto) {
  Invoke-Nativo { & ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -p $puerto "$Usuario@127.0.0.1" true 2>$null } | Out-Null
  return ($LASTEXITCODE -eq 0)
}

# Ejecuta por ssh mandando $entrada tal cual (solo "\n"): una tubería de PowerShell añade "\r".
function Invoke-SshConEntrada([int]$puerto, [string]$comando, [string]$entrada) {
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = (Get-Command ssh).Source
  $psi.Arguments = "-o BatchMode=yes -p $puerto $Usuario@127.0.0.1 $comando"
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $p = [Diagnostics.Process]::Start($psi)
  $p.StandardInput.Write($entrada)
  $p.StandardInput.Close()
  $p.WaitForExit()
  return $p.ExitCode
}

# --- Datos ---
$inventario = Get-Content -Raw -Encoding UTF8 (Join-Path $raiz 'inventario\hosts.yml')
function Get-IpFicha([string]$h) {
  $m = [regex]::Match($inventario, "(?m)^\s*$([regex]::Escape($h)):\s*\{\s*ip_ficha:\s*([0-9.]+)")
  if ($m.Success) { return $m.Groups[1].Value } else { return $null }
}
$maquinas = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'maquinas.psd1')
if (-not $Perfil) { $Perfil = $Nombre }
$m = $maquinas[$Perfil]
if (-not $m) { throw "No hay perfil '$Perfil' en maquinas.psd1 ($($maquinas.Keys -join ', '))" }

if ($Prueba) {
  if (Get-IpFicha $Nombre) { throw "En -Prueba usa un nombre fuera del inventario (p. ej. ben-hua-mon99), no $Nombre" }
  $puerto = $PuertoPrueba; $modoVm = 'prueba'; $ip = $null
} else {
  if ($Nombre -ne $Perfil) { throw '-Perfil solo se usa con -Prueba' }
  $ip = Get-IpFicha $Nombre
  if (-not $ip) { throw "No encontré ip_ficha de $Nombre en inventario/hosts.yml" }
  $puerto = $m.PuertoSsh; $modoVm = $Modo
}

$contrasena = $env:RAIZ_VM_CONTRASENA
if (-not $contrasena) { throw 'Falta $env:RAIZ_VM_CONTRASENA (contraseña del usuario de la VM)' }
$authkey = ''
if ($modoVm -eq 'dev') {
  $authkey = "$env:TS_AUTHKEY"
  if ($authkey -and $authkey -notlike 'tskey-*') { throw 'TS_AUTHKEY debe empezar con tskey-' }
  if (-not $authkey -and -not $SoloPreparar) { throw 'Falta $env:TS_AUTHKEY (reutilizable, tag:raiz)' }
}

$existe = [bool]((& $vbm list vms) -match "^`"$([regex]::Escape($Nombre))`" ")
if ($existe -and -not $SoloPreparar) { throw "Ya existe la VM $Nombre; no la toco (usa -SoloPreparar para repetir la preparación)." }
if (-not $existe -and $SoloPreparar) { throw "No existe la VM $Nombre" }
if (-not $existe) {
  if (-not $Iso) {
    $Iso = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter 'debian-13*-amd64-DVD-1.iso' -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $Iso) { throw 'No encontré la ISO de Debian 13 en Descargas; usa -Iso <ruta>' }
  }
  if (-not $Puente -and $Nombre -ne 'hq-xal-ctl01') {
    # La misma tarjeta que usa el nodo de control
    $Puente = (Invoke-Nativo { & $vbm showvminfo hq-xal-ctl01 --machinereadable 2>$null } |
      Select-String '^bridgeadapter2="(.*)"').Matches.Groups[1].Value
  }
  if (-not $Puente) {
    # Sin ctl01 (entorno vacío, #72): la tarjeta física encendida que lleva la ruta por omisión,
    # entre las que VirtualBox puede usar de puente (mismo criterio que windows/comun.ps1).
    $puentes = @{}; $n = $null
    foreach ($l in (& $vbm list bridgedifs)) {
      if ("$l" -match '^Name:\s+(.*)$') { $n = $Matches[1].Trim() }
      elseif ("$l" -match '^Status:\s+Up' -and $n) { $puentes[$n] = $true }
    }
    $Puente = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | ForEach-Object {
      $t = Get-NetAdapter -InterfaceIndex $_.ifIndex -ErrorAction SilentlyContinue
      if ($t -and $t.Status -eq 'Up' -and $puentes.ContainsKey($t.InterfaceDescription) -and
          $t.InterfaceDescription -notmatch 'Hyper-V|VirtualBox|Virtual|Loopback|VPN|TAP|Tailscale|WireGuard|ZeroTier') {
        [pscustomobject]@{ Tarjeta = $t.InterfaceDescription; Metrica = $_.RouteMetric }
      }
    } | Sort-Object Metrica | Select-Object -First 1 -ExpandProperty Tarjeta
    if (-not $Puente) { throw 'No pude deducir la tarjeta puente; usa -Puente <nombre> (VBoxManage list bridgedifs)' }
  }
}

$tiempos = [ordered]@{ crear = 0; instalar = 0; preparar = 0 }
$total = [Diagnostics.Stopwatch]::StartNew()
$estado = 'error'
function Set-Fase([string]$fase, [scriptblock]$bloque) {
  Write-Host ("{0:HH:mm:ss} {1}: {2}" -f (Get-Date), $Nombre, $fase)
  $reloj = [Diagnostics.Stopwatch]::StartNew()
  try { & $bloque } finally { $tiempos[$fase] = [math]::Round($reloj.Elapsed.TotalSeconds) }
}

try {
  if (-not $existe) {
    Set-Fase 'crear' {
      Invoke-Nativo { & ssh-keygen -R "[127.0.0.1]:$puerto" 2>$null } | Out-Null   # huella de una VM anterior
      & (Join-Path $PSScriptRoot 'crear-vm-debian.ps1') -Nombre $Nombre -PuertoSsh $puerto -Cpus $m.Cpus `
        -MemoriaMB $m.MemoriaMB -Usuario $Usuario -Contrasena $contrasena -UsuariosGitHub $UsuarioGitHub `
        -Iso $Iso -Puente $Puente | Out-Host
    }
  }

  Set-Fase 'instalar' {
    $limite = (Get-Date).AddMinutes($MinutosInstalacion)
    while (-not (Test-Ssh $puerto)) {
      if ((Get-Date) -gt $limite) { throw "Sin SSH en 127.0.0.1:$puerto tras $MinutosInstalacion min" }
      Start-Sleep -Seconds 15
    }
  }

  Set-Fase 'preparar' {
    $script = Join-Path $raiz 'scripts\preparar-vm-debian.sh'
    Invoke-Nativo { & scp -q -o BatchMode=yes -P $puerto $script "${Usuario}@127.0.0.1:/home/$Usuario/preparar-vm-debian.sh" }
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo copiar preparar-vm-debian.sh' }
    $vars = "MODO=$modoVm"
    if ($ip) { $vars += " IP_FICHA=$ip" }
    if ($authkey) { $vars += ' TS_AUTHKEY_STDIN=1' }
    $cmd = "sudo -S -p '' $vars bash /home/$Usuario/preparar-vm-debian.sh $Nombre $($m.GitHub -join ' ')"
    # Línea 1: contraseña para sudo -S. Línea 2: authkey (si hay) para el script.
    $codigo = Invoke-SshConEntrada $puerto $cmd ("$contrasena`n$authkey`n")
    if ($codigo -ne 0) { throw "preparar-vm-debian.sh terminó con código $codigo" }
    if ($modoVm -eq 'dev') {
      $ts = Invoke-Nativo { & ssh -o BatchMode=yes -p $puerto "$Usuario@127.0.0.1" 'tailscale status --peers=false' 2>&1 }
      if ("$ts" -match "\b$([regex]::Escape($Nombre))-\d+\b") {
        throw "$Nombre quedó con sufijo en Tailscale: borra la máquina vieja y la nueva en la consola y repite con -SoloPreparar"
      }
    }
  }

  $huella = Invoke-Nativo { & ssh -o BatchMode=yes -p $puerto "$Usuario@127.0.0.1" 'ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub' 2>$null }
  $estado = if ($Prueba) { "prueba puerto=$puerto" } else { "listo $ip" }
  Write-Host "Huella SSH (compárala con la que vea hq-xal-ctl01): $huella"
} catch {
  $estado = "error $($_.Exception.Message)"
  throw
} finally {
  $contrasena = $null; $authkey = $null
  $csv = Join-Path $Carpeta 'tiempos.csv'
  if (-not (Test-Path $csv)) {
    [IO.File]::WriteAllText($csv, "fecha,nombre,perfil,crear_s,instalar_s,preparar_s,total_s,estado`n", (New-Object Text.UTF8Encoding $false))
  }
  $linea = '{0},{1},{2},{3},{4},{5},{6},{7}' -f (Get-Date -Format s), $Nombre, $Perfil, $tiempos['crear'],
    $tiempos['instalar'], $tiempos['preparar'], [math]::Round($total.Elapsed.TotalSeconds), ($estado -replace '[,\r\n]', ' ')
  [IO.File]::AppendAllText($csv, "$linea`n", (New-Object Text.UTF8Encoding $false))
}
Write-Host ("Listo: {0} en {1:hh\:mm\:ss} ({2}). Tiempos en {3}" -f $Nombre, $total.Elapsed, $estado, (Join-Path $Carpeta 'tiempos.csv'))
