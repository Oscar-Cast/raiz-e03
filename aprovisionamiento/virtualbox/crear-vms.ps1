<#
.SYNOPSIS
  Crea y prepara, sin entrar a ellas, las VMs Debian de esta laptop (VirtualBox) (#69).

.DESCRIPTION
  Para cada VM de vms.psd1 (o solo las de -Solo):
    1. Si no existe, la crea con crear-vm-debian.ps1 (instalación desatendida, NAT + Puente).
       Todas se instalan a la vez.
    2. Espera a que responda por SSH en 127.0.0.1:<PuertoSsh>.
    3. Copia scripts/preparar-vm-debian.sh y lo ejecuta con sudo: usuario "ansible" con las llaves
       de GitHub, IP de la ficha (de inventario/hosts.yml) en el adaptador puente y, en -Modo dev,
       la unión a Tailscale con tag:raiz.
  Se puede ejecutar otra vez: no toca VMs que ya existen y la preparación es repetible.

  Secretos (nunca en el repo ni en la línea de comandos):
    - Contraseña del usuario de la VM: variable RAIZ_VM_CONTRASENA o se pide sin mostrarla.
    - Authkey de Tailscale (solo -Modo dev): variable TS_AUTHKEY o se pide sin mostrarla.
      Reutilizable, con tag:raiz y caducidad corta. Viaja a la VM por la entrada estándar de ssh.

  Antes de recrear una VM en dev, borra la máquina vieja en la consola de Tailscale; si no, la nueva
  se registra como <host>-1 (el script lo detecta y avisa).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\virtualbox\crear-vms.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\virtualbox\crear-vms.ps1 -Solo hq-xal-mon01
#>
[CmdletBinding()]
param(
  [string[]]$Solo,
  [ValidateSet('dev', 'lan')][string]$Modo = 'dev',
  [string]$Iso,
  [string]$Puente,
  [string]$Usuario = 'cosa',
  [string]$UsuarioGitHub = 'Oscar-Cast',
  [int]$EsperaMinutos = 40
)
$ErrorActionPreference = 'Stop'
$raiz = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$vbm = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$inicio = Get-Date

function Get-Secreto([string]$variable, [string]$pregunta) {
  $valor = [Environment]::GetEnvironmentVariable($variable)
  if ($valor) { return $valor }
  $seguro = Read-Host -AsSecureString $pregunta
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro)
  try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

function Test-Ssh([int]$puerto) {
  $ErrorActionPreference = 'Continue'   # en PS 5.1, 2>$null con Stop detiene el script
  & ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -p $puerto "$Usuario@127.0.0.1" true 2>$null
  return ($LASTEXITCODE -eq 0)
}

# Ejecuta un comando por ssh mandando $entrada por la entrada estándar tal cual (solo "\n"):
# una tubería de PowerShell añadiría "\r" y rompería la contraseña de sudo.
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
$specs = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'vms.psd1')
$nombres = @($specs.Keys | Sort-Object)
if ($Solo) {
  $desconocidos = $Solo | Where-Object { $_ -notin $nombres }
  if ($desconocidos) { throw "No están en vms.psd1: $($desconocidos -join ', ')" }
  $nombres = @($Solo)
}
$inventario = Get-Content -Raw -Encoding UTF8 (Join-Path $raiz 'inventario\hosts.yml')
$ips = @{}
foreach ($n in $nombres) {
  $m = [regex]::Match($inventario, "(?m)^\s*$([regex]::Escape($n)):\s*\{\s*ip_ficha:\s*([0-9.]+)")
  if (-not $m.Success) { throw "No encontré ip_ficha de $n en inventario/hosts.yml" }
  $ips[$n] = $m.Groups[1].Value
}

$existentes = & $vbm list vms
$porCrear = @($nombres | Where-Object { -not ($existentes -match "^`"$_`" ") })

if ($porCrear) {
  if (-not $Iso) {
    $Iso = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter 'debian-13*-amd64-DVD-1.iso' -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $Iso) { throw 'No encontré la ISO de Debian 13 en Descargas; usa -Iso <ruta>' }
  }
  if (-not $Puente) {
    # La misma tarjeta que usa el nodo de control
    $Puente = (& $vbm showvminfo hq-xal-ctl01 --machinereadable 2>$null | Select-String '^bridgeadapter2="(.*)"').Matches.Groups[1].Value
    if (-not $Puente) { throw 'No pude deducir la tarjeta puente de hq-xal-ctl01; usa -Puente <nombre>' }
  }
}

Write-Host "VMs: $($nombres -join ', ')  ·  por crear: $(if ($porCrear) { $porCrear -join ', ' } else { 'ninguna' })  ·  modo $Modo"
$contrasena = Get-Secreto 'RAIZ_VM_CONTRASENA' "Contraseña del usuario $Usuario en las VMs"
if (-not $contrasena) { throw 'La contraseña no puede quedar vacía' }
$authkey = ''
if ($Modo -eq 'dev') {
  $authkey = Get-Secreto 'TS_AUTHKEY' 'Authkey de Tailscale (reutilizable, tag:raiz; Enter si todas ya están en la tailnet)'
  if (-not $authkey) {
    if ($porCrear) { throw "Hay VMs nuevas ($($porCrear -join ', ')): hace falta la authkey" }
    Write-Warning 'Sin authkey: solo funciona si las VMs ya están en la tailnet'
  } elseif ($authkey -notlike 'tskey-*') { throw 'La authkey debe empezar con tskey-' }
}

# --- 1. Crear (en paralelo: crear-vm-debian.ps1 arranca la instalación y regresa) ---
foreach ($n in $porCrear) {
  $s = $specs[$n]
  & { $ErrorActionPreference = 'Continue'; & ssh-keygen -R "[127.0.0.1]:$($s.PuertoSsh)" 2>$null } | Out-Null   # huella de una VM anterior
  & (Join-Path $PSScriptRoot 'crear-vm-debian.ps1') -Nombre $n -PuertoSsh $s.PuertoSsh -Cpus $s.Cpus `
    -MemoriaMB $s.MemoriaMB -Usuario $Usuario -Contrasena $contrasena -UsuariosGitHub $UsuarioGitHub `
    -Iso $Iso -Puente $Puente
}

# --- 2. Esperar SSH ---
$limite = (Get-Date).AddMinutes($EsperaMinutos)
$pendientes = [Collections.Generic.List[string]]$nombres
while ($pendientes.Count -gt 0) {
  foreach ($n in @($pendientes)) {
    if (Test-Ssh $specs[$n].PuertoSsh) {
      Write-Host ("{0:HH:mm:ss} SSH listo: {1}" -f (Get-Date), $n)
      [void]$pendientes.Remove($n)
    }
  }
  if ($pendientes.Count -eq 0) { break }
  if ((Get-Date) -gt $limite) { throw "Sin SSH tras $EsperaMinutos min: $($pendientes -join ', ')" }
  Start-Sleep -Seconds 15
}

# --- 3. Preparar ---
$script = Join-Path $raiz 'scripts\preparar-vm-debian.sh'
$fallas = @()
foreach ($n in $nombres) {
  $s = $specs[$n]
  Write-Host "==> Preparando $n ($($ips[$n]))"
  & scp -q -o BatchMode=yes -P $s.PuertoSsh $script "${Usuario}@127.0.0.1:/home/$Usuario/preparar-vm-debian.sh"
  if ($LASTEXITCODE -ne 0) { $fallas += $n; continue }
  $vars = "MODO=$Modo IP_FICHA=$($ips[$n])"
  if ($Modo -eq 'dev') { $vars += ' TS_AUTHKEY=-' }
  $cmd = "sudo -S -p '' $vars bash /home/$Usuario/preparar-vm-debian.sh $n $($s.GitHub -join ' ')"
  # Línea 1: contraseña para sudo -S. Línea 2: authkey para el script (TS_AUTHKEY=-).
  $codigo = Invoke-SshConEntrada $s.PuertoSsh $cmd ("$contrasena`n$authkey`n")
  if ($codigo -ne 0) { $fallas += $n; continue }
  if ($Modo -eq 'dev') {
    $estado = & { $ErrorActionPreference = 'Continue'; & ssh -o BatchMode=yes -p $s.PuertoSsh "$Usuario@127.0.0.1" 'tailscale status --peers=false' 2>&1 }
    if ("$estado" -match "\b$([regex]::Escape($n))-\d+\b") {
      Write-Warning "$n se registró con sufijo en Tailscale: borra la máquina vieja en la consola y la nueva, y vuelve a ejecutar."
      $fallas += $n
    }
  }
}
$contrasena = $null; $authkey = $null

# --- Resumen ---
Write-Host ''
Write-Host 'Huellas SSH (compáralas con las que vea hq-xal-ctl01):'
foreach ($n in $nombres) {
  $h = & { $ErrorActionPreference = 'Continue'; & ssh -o BatchMode=yes -p $specs[$n].PuertoSsh "$Usuario@127.0.0.1" 'ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub' 2>$null }
  Write-Host "  $n  $h"
}
Write-Host ("Duración: {0:N0} min" -f ((Get-Date) - $inicio).TotalMinutes)
if ($fallas) { throw "Fallaron: $($fallas -join ', ')" }
Write-Host 'Listo. Siguiente (en hq-xal-ctl01): ssh-keygen -R <host> por cada VM recreada y make aplicar.'
