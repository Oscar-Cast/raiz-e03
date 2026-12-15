<#
.SYNOPSIS
  Reconstruye una VM de VMware desde cero (destruir + crear + preparar) y mide el tiempo: el RTO.

.DESCRIPTION
  Pensado para el simulacro de la defensa y para `make reconstruir HOST=<host>` (contrato #83).
  1. Si existe <Carpeta>\<host>\<host>.vmx (creada por crear-vm.ps1), la apaga y la borra con
     destruir-vm.ps1. Las VMs hechas a mano fuera de -Carpeta no se tocan: si alguna con el mismo
     nombre sigue encendida, crear-vm.ps1 se detiene.
  2. Llama a crear-vm.ps1 con los mismos parámetros.
  3. Agrega una fila a <Carpeta>\reconstrucciones.csv con los segundos de destruir, crear y total.
  Termina con código 0 solo si la VM respondio "listo" (o "prueba" con -Prueba).
  Pide confirmacion antes de borrar (una sola vez). Un agente (Claude) nunca usa -Confirm:$false:
  la confirmacion es de la persona (CLAUDE.md, regla 7).

  Antes, en dev: borra el equipo <host> en la consola de Tailscale (si no, la VM nueva entra como
  <host>-1). Despues, desde ctl01: ssh-keygen -R <host> y make probar LIMITE=<host>.

.EXAMPLE
  $env:TS_AUTHKEY = '<SECRETO>'
  .\aprovisionamiento\vmware\reconstruir-vm.ps1 -Nombre ben-coa-nas01

.EXAMPLE
  .\aprovisionamiento\vmware\reconstruir-vm.ps1 -Nombre ben-hua-srv99 -Perfil ben-coa-srv01 -Prueba
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
  [Parameter(Mandatory)][ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')]
  [string]$Nombre,
  [string]$Perfil,
  [switch]$Prueba,
  [ValidateSet('dev', 'lan')][string]$Modo = 'dev',
  [string[]]$UsuariosGitHub,
  [string]$RedPuente,
  [string]$Carpeta = (Join-Path $env:USERPROFILE 'Documents\Virtual Machines\raiz'),
  [string]$Isos = (Join-Path $env:USERPROFILE 'Documents\Virtual Machines\isos-raiz')
)
$ErrorActionPreference = 'Stop'

$vmx = Join-Path (Join-Path $Carpeta $Nombre) "$Nombre.vmx"
if (-not $PSCmdlet.ShouldProcess($Nombre, 'Reconstruir desde cero (borra la VM actual y sus discos si existe)')) { return }

$total = [Diagnostics.Stopwatch]::StartNew()
$destruirS = 0
if (Test-Path $vmx) {
  Write-Host "==> Destruyendo $Nombre"
  $reloj = [Diagnostics.Stopwatch]::StartNew()
  & (Join-Path $PSScriptRoot 'destruir-vm.ps1') -Nombre $Nombre -Carpeta $Carpeta -Confirm:$false
  $destruirS = [math]::Round($reloj.Elapsed.TotalSeconds)
} else {
  Write-Host "==> $Nombre no existe en $Carpeta; solo se crea"
}

# La llave de Tailscale la lee crear-vm.ps1 de $env:TS_AUTHKEY
$crear = @{ Nombre = $Nombre; Carpeta = $Carpeta; Isos = $Isos; Modo = $Modo }
if ($Perfil) { $crear.Perfil = $Perfil }
if ($Prueba) { $crear.Prueba = $true }
if ($UsuariosGitHub) { $crear.UsuariosGitHub = $UsuariosGitHub }
if ($RedPuente) { $crear.RedPuente = $RedPuente }

$reloj = [Diagnostics.Stopwatch]::StartNew()
$estado = 'listo'
try {
  & (Join-Path $PSScriptRoot 'crear-vm.ps1') @crear
} catch {
  $estado = "error: $($_.Exception.Message)"
}
$crearS = [math]::Round($reloj.Elapsed.TotalSeconds)
$totalS = [math]::Round($total.Elapsed.TotalSeconds)

$csv = Join-Path $Carpeta 'reconstrucciones.csv'
if (-not (Test-Path $csv)) {
  [IO.File]::WriteAllText($csv, "fecha,nombre,destruir_s,crear_s,total_s,resultado`n", (New-Object Text.UTF8Encoding $false))
}
Add-Content -Encoding UTF8 $csv ("{0},{1},{2},{3},{4},{5}" -f (Get-Date -Format s), $Nombre, $destruirS, $crearS, $totalS, ($estado -replace '[,\r\n]', ' '))

if ($estado -ne 'listo') { throw "Reconstruccion de $Nombre fallida tras $totalS s ($estado)" }
Write-Host ""
Write-Host ("RTO de {0}: {1} s (destruir {2} s, crear {3} s). Registro: {4}" -f $Nombre, $totalS, $destruirS, $crearS, $csv)
