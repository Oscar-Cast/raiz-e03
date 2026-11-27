<#
.SYNOPSIS
  Crea una VM Debian 13 en VirtualBox (Windows) lista para scripts/preparar-vm-debian.sh en MODO=lan.

.DESCRIPTION
  - Adaptador 1 NAT (internet) con redirección 127.0.0.1:<PuertoSsh> -> 22.
  - Adaptador 2 Puente sobre la tarjeta de la red del equipo.
  - Instalación desatendida con la plantilla debian13-servidor.preseed.cfg (sin escritorio,
    con SSH, instalando por el adaptador NAT) y las llaves de GitHub del usuario local.
  No borra ni modifica VMs existentes: si ya existe una VM con ese nombre, se detiene.

.EXAMPLE
  .\aprovisionamiento\virtualbox\crear-vm-debian.ps1 -Nombre hq-xal-mon01 -PuertoSsh 2223 `
     -Usuario cosa -Contrasena '<SECRETO>' -UsuariosGitHub Oscar-Cast `
     -Iso C:\Users\yo\Downloads\debian-13.7.0-amd64-DVD-1.iso -Puente 'Realtek ... WiFi 6 PCI-E NIC'
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')]
  [string]$Nombre,
  [Parameter(Mandatory)][string]$Iso,
  [Parameter(Mandatory)][string]$Puente,
  [Parameter(Mandatory)][int]$PuertoSsh,
  [Parameter(Mandatory)][string]$Usuario,
  [Parameter(Mandatory)][string]$Contrasena,
  [Parameter(Mandatory)][string[]]$UsuariosGitHub,
  [int]$Cpus = 1,
  [int]$MemoriaMB = 1024,
  [int]$DiscoGB = 20,
  [int[]]$DiscosExtraGB = @(),
  [string]$Dominio = 'int.litoralcafe.mx'
)
$ErrorActionPreference = 'Stop'
$vbm = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
function Invoke-Vbm {
  # VBoxManage escribe el progreso en stderr; en PowerShell 5.1 eso no debe contar como error.
  $ErrorActionPreference = 'Continue'
  & $vbm @args 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage $($args -join ' ') falló ($LASTEXITCODE)" }
}

if (-not (Test-Path $Iso)) { throw "No existe la ISO: $Iso" }
if ((& $vbm list vms) -match "^`"$Nombre`" ") { throw "Ya existe una VM llamada $Nombre; no la toco." }

# Plantilla con las llaves de GitHub sustituidas
$plantilla = Join-Path $PSScriptRoot 'debian13-servidor.preseed.cfg'
$render = Join-Path $env:TEMP "raiz-$Nombre.preseed.cfg"
$texto = (Get-Content -Raw -Encoding UTF8 $plantilla).Replace('__RAIZ_GITHUB__', ($UsuariosGitHub -join ' '))
[IO.File]::WriteAllText($render, $texto.Replace("`r`n", "`n"), (New-Object Text.UTF8Encoding $false))

$carpeta = Join-Path (Join-Path $env:USERPROFILE 'VirtualBox VMs') $Nombre
Invoke-Vbm createvm --name $Nombre --ostype Debian13_64 --register
Invoke-Vbm modifyvm $Nombre --cpus $Cpus --memory $MemoriaMB --vram 16 --graphicscontroller vmsvga `
  --firmware bios --ioapic on --rtc-use-utc on --audio-enabled off `
  --nic1 nat --nic-type1 82540EM --nat-pf1 "ssh,tcp,127.0.0.1,$PuertoSsh,,22" `
  --nic2 bridged --nic-type2 82540EM --bridge-adapter2 $Puente `
  --boot1 disk --boot2 dvd --boot3 none --boot4 none
Invoke-Vbm storagectl $Nombre --name SATA --add sata --controller IntelAhci --portcount (2 + $DiscosExtraGB.Count) --bootable on
Invoke-Vbm createmedium disk --filename "$carpeta\$Nombre.vdi" --size ($DiscoGB * 1024) --format VDI
Invoke-Vbm storageattach $Nombre --storagectl SATA --port 0 --device 0 --type hdd --medium "$carpeta\$Nombre.vdi"
$puerto = 2   # el puerto 1 lo usa la ISO durante la instalación desatendida
foreach ($gb in $DiscosExtraGB) {
  $vdi = "$carpeta\$Nombre-extra$($puerto - 1).vdi"
  Invoke-Vbm createmedium disk --filename $vdi --size ($gb * 1024) --format VDI
  Invoke-Vbm storageattach $Nombre --storagectl SATA --port $puerto --device 0 --type hdd --medium $vdi
  $puerto++
}

Invoke-Vbm unattended install $Nombre --iso=$Iso --user=$Usuario --password=$Contrasena `
  --full-user-name=$Usuario --hostname="$Nombre.$Dominio" --locale=es_MX --country=MX `
  --time-zone=America/Mexico_City --script-template=$render --start-vm=headless
Remove-Item $render -ErrorAction SilentlyContinue

Write-Host ""
Write-Host "Instalando $Nombre (sin ventana; 10-20 min). Cuando responda SSH:"
Write-Host "  ssh -p $PuertoSsh $Usuario@127.0.0.1"
