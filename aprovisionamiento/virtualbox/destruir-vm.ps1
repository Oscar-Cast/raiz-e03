<#
.SYNOPSIS
  Apaga y borra, con sus discos, una VM de VirtualBox del inventario (#72). Pide confirmación.

.DESCRIPTION
  Sirve en las dos laptops con VirtualBox: la del orquestador (Debian: ctl01, mon01, ldap01, idp01)
  y la de Fátima (clones Windows de aprovisionamiento/windows: ben-cor-dc01, ben-cor-mail01).
  Solo borra:
    - VMs cuyo nombre está en inventario/hosts.yml, o nombres de prueba que terminan en 9x
      (p. ej. ben-hua-mon99, ben-hua-dc99);
    - nunca las imágenes base (raiz-base-*) ni VMs fuera del convenio de nombres.
  En un clon enlazado, --delete borra solo el disco de diferencias del clon: la base queda intacta.
  Después, quita el equipo de la tailnet (destruir-todo.ps1 lo hace por la API; si no, la consola),
  o la VM nueva entrará como <host>-1.
  Un agente (Claude) nunca usa -Confirm:$false por su cuenta: la confirmación es de la persona
  (CLAUDE.md, regla 7). destruir-todo.ps1 la pide una sola vez, al principio, para todo.

.EXAMPLE
  .\aprovisionamiento\virtualbox\destruir-vm.ps1 -Nombre ben-hua-mon99
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
  [Parameter(Mandatory)][ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')]
  [string]$Nombre,
  [int]$SegundosApagado = 60
)
$ErrorActionPreference = 'Stop'
$raiz = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$vbm = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
function Invoke-Vbm {
  $ErrorActionPreference = 'Continue'
  $salida = & $vbm @args 2>&1 | ForEach-Object { "$_" }
  [pscustomobject]@{ Codigo = $LASTEXITCODE; Salida = @($salida) }
}
function Test-Vm([string]$lista) { [bool]((& $vbm list $lista) -match "^`"$([regex]::Escape($Nombre))`" ") }

$inventario = Get-Content -Raw -Encoding UTF8 (Join-Path $raiz 'inventario\hosts.yml')
$enInventario = $inventario -match "(?m)^\s*$([regex]::Escape($Nombre)):\s*\{\s*ip_ficha:"
if (-not $enInventario -and $Nombre -notmatch '9[0-9]$') {
  throw "$Nombre no está en inventario/hosts.yml ni es un nombre de prueba (…9x): no lo borro."
}
if (-not (Test-Vm 'vms')) { Write-Host "No existe la VM $Nombre en esta laptop: nada que borrar."; return }

if ($PSCmdlet.ShouldProcess($Nombre, 'Apagar y borrar la VM con sus discos')) {
  if (Test-Vm 'runningvms') {
    Invoke-Vbm controlvm $Nombre acpipowerbutton | Out-Null
    $limite = (Get-Date).AddSeconds($SegundosApagado)
    while ((Test-Vm 'runningvms') -and (Get-Date) -lt $limite) { Start-Sleep -Seconds 3 }
    if (Test-Vm 'runningvms') { Invoke-Vbm controlvm $Nombre poweroff | Out-Null }
    # La sesión tarda unos segundos en soltar el candado de la VM después de apagarse
    $limite = (Get-Date).AddSeconds(30)
    while ((Test-Vm 'runningvms') -and (Get-Date) -lt $limite) { Start-Sleep -Seconds 2 }
    Start-Sleep -Seconds 3
  }
  # Carpeta de la VM (antes de desregistrarla): --delete no borra los archivos de la instalación
  # desatendida (Unattended-*: preseed con la contraseña), que quedan ahí.
  $cfg = ((Invoke-Vbm showvminfo $Nombre --machinereadable).Salida | Select-String '^CfgFile="(.*)"$').Matches.Groups[1].Value
  $r = Invoke-Vbm unregistervm $Nombre --delete
  if ($r.Codigo -ne 0) { throw "VBoxManage unregistervm $Nombre --delete falló ($($r.Codigo)): $($r.Salida -join ' ')" }
  if ($cfg) {
    $dir = Split-Path ($cfg -replace '\\\\', '\')
    # Solo si la carpeta se llama como la VM (nunca una carpeta compartida de VMs)
    if ((Split-Path $dir -Leaf) -eq $Nombre -and (Test-Path -LiteralPath $dir)) { Remove-Item -LiteralPath $dir -Recurse -Force }
  }
  Write-Host "Borrada $Nombre."
}
