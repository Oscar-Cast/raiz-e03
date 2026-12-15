<#
.SYNOPSIS
  Apaga y borra (con sus discos) una VM creada por crear-vm.ps1. Pide confirmacion.

.DESCRIPTION
  Solo borra <Carpeta>\<host> si tiene la marca creada-por-crear-vm.txt que deja crear-vm.ps1: las
  VMs hechas a mano no se tocan aunque -Carpeta apunte a donde estan. Despues, borra el equipo en la
  consola de Tailscale; si no, la VM nueva entra como <host>-1 (docs/runbook.md, paso 3).
  Un agente (Claude) nunca usa -Confirm:$false: la confirmacion es de la persona (CLAUDE.md, regla 7).

.EXAMPLE
  .\aprovisionamiento\vmware\destruir-vm.ps1 -Nombre ben-hua-nas99
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
  [Parameter(Mandatory)][ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')]
  [string]$Nombre,
  [string]$Carpeta = (Join-Path $env:USERPROFILE 'Documents\Virtual Machines\raiz')
)
$ErrorActionPreference = 'Stop'
$ws = Join-Path $env:ProgramFiles 'VMware\VMware Workstation'
if (-not (Test-Path "$ws\vmrun.exe")) { $ws = Join-Path ${env:ProgramFiles(x86)} 'VMware\VMware Workstation' }
$vmrun = Join-Path $ws 'vmrun.exe'
function Invoke-Nativo([string[]]$Argumentos) {
  $ErrorActionPreference = 'Continue'
  $salida = & $vmrun -T ws @Argumentos 2>&1 | ForEach-Object { "$_" }
  [pscustomobject]@{ Codigo = $LASTEXITCODE; Salida = @($salida) }
}

$dir = Join-Path $Carpeta $Nombre
$vmx = Join-Path $dir "$Nombre.vmx"
if (-not (Test-Path $vmx)) { throw "No existe $vmx" }
if (-not (Test-Path (Join-Path $dir 'creada-por-crear-vm.txt'))) {
  throw "$dir no tiene la marca creada-por-crear-vm.txt: no la creo crear-vm.ps1 y no la borro."
}

if ($PSCmdlet.ShouldProcess($vmx, 'Apagar y borrar la VM con sus discos')) {
  if ((Invoke-Nativo @('list')).Salida -contains $vmx) {
    Invoke-Nativo @('stop', $vmx, 'soft') | Out-Null
    if ((Invoke-Nativo @('list')).Salida -contains $vmx) { Invoke-Nativo @('stop', $vmx, 'hard') | Out-Null }
  }
  $r = Invoke-Nativo @('deleteVM', $vmx)
  if ($r.Codigo -ne 0) {
    # Respaldo: si la ventana de VMware tiene la VM abierta (aunque este apagada), deleteVM la abre a
    # traves de ella y responde "Permisos insuficientes" (visto el 11-dic con una VM de prueba lanzada
    # por lanzar-remoto.ps1). Con la VM apagada y la marca comprobada arriba, basta con borrar su carpeta.
    $limite = (Get-Date).AddSeconds(60)
    while ((Invoke-Nativo @('list')).Salida -contains $vmx) {
      if ((Get-Date) -gt $limite) { throw "vmrun deleteVM fallo ($($r.Codigo)): $($r.Salida -join ' ') y la VM sigue encendida" }
      Start-Sleep -Seconds 3
    }
    Write-Warning "vmrun deleteVM fallo ($($r.Salida -join ' ')); la VM esta apagada: borro su carpeta directamente."
    Write-Warning "Si la ventana de VMware la sigue mostrando, quitala de la lista (clic derecho > Remove)."
  }
  if (Test-Path $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
  Write-Host "Borrada $Nombre. Quita tambien el equipo '$Nombre' en la consola de Tailscale."
}
