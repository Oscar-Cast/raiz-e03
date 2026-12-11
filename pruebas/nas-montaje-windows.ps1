<#
.SYNOPSIS
  U4: monta el NAS desde un cliente Windows con la cuenta de prueba nas-prueba, escribe y lee un
  archivo, comprueba que el recurso de otra planta se niega y deja todo como estaba.

.DESCRIPTION
  Sirve en cualquier Windows que alcance el NAS: una laptop del equipo en la tailnet o una VM
  Windows (ben-cor-*; ahí Tailscale no da DNS, así que pasa -Servidor con la IP de Tailscale o la
  de la ficha). La contraseña es vault_nas_prueba_password: en $env:NAS_CLAVE o se pide sin eco.
  Es la contraparte Windows de pruebas/nas-montaje.yml (cliente Linux).
  En el entorno lan el nombre ben-coa-nas01 no resuelve (solo existe en MagicDNS): pasa siempre
  -Servidor con la ip_ficha del NAS (inventario/hosts.yml).

.EXAMPLE
  .\pruebas\nas-montaje-windows.ps1                       # en una laptop con MagicDNS
.EXAMPLE
  .\pruebas\nas-montaje-windows.ps1 -Servidor 100.x.y.z   # en una VM Windows sin MagicDNS
.EXAMPLE
  .\pruebas\nas-montaje-windows.ps1 -Servidor 10.10.17.12 # entorno lan: ip_ficha del NAS
#>
[CmdletBinding()]
param(
  [string]$Servidor = 'ben-coa-nas01',
  [string]$Usuario = 'nas-prueba',
  [string]$Recurso = 'coatepec',
  [string]$RecursoAjeno = 'huatusco'
)
$ErrorActionPreference = 'Stop'

$clave = if ($env:NAS_CLAVE) { ConvertTo-SecureString $env:NAS_CLAVE -AsPlainText -Force }
         else { Read-Host -AsSecureString "Contrasena de $Usuario (vault_nas_prueba_password)" }
$cred = New-Object Management.Automation.PSCredential ($Usuario, $clave)
$unidad = 'RaizNasPrueba'
$archivo = "prueba-montaje-$($env:COMPUTERNAME.ToLower()).txt"
$marca = [guid]::NewGuid().ToString('N')

function Remove-Unidad {
  # net.exe avisa por stderr si no hay conexion; en PowerShell 5.1 eso no debe contar como error
  $ErrorActionPreference = 'Continue'
  if (Get-PSDrive -Name $unidad -ErrorAction SilentlyContinue) { Remove-PSDrive -Name $unidad -Force }
  # Cierra la sesion SMB con el servidor para no dejar credenciales en cache
  & net.exe use "\\$Servidor\$Recurso" /delete /y 2>$null | Out-Null
  & net.exe use "\\$Servidor\IPC`$" /delete /y 2>$null | Out-Null
}

try {
  Write-Host "==> Montando \\$Servidor\$Recurso como $Usuario"
  New-PSDrive -Name $unidad -PSProvider FileSystem -Root "\\$Servidor\$Recurso" -Credential $cred | Out-Null
  # Ruta UNC completa con el proveedor explicito: con "${unidad}:\" PowerShell 5.1 duplica la
  # raiz cuando el script se ejecuta desde una ruta UNC (p. ej. \\wsl.localhost\...)
  $ruta = "Microsoft.PowerShell.Core\FileSystem::\\$Servidor\$Recurso\$archivo"
  Set-Content -Path $ruta -Value $marca -Encoding ascii
  $leido = (Get-Content -Path $ruta -Raw).Trim()
  if ($leido -ne $marca) { throw "Lo leido del NAS no coincide con lo escrito" }
  $smb = Get-SmbConnection -ServerName $Servidor -ErrorAction SilentlyContinue | Select-Object -First 1
  $detalle = if ($smb) { "SMB $($smb.Dialect), cifrado=$($smb.Encrypted)" } else { 'SMB' }
  Remove-Item -Path $ruta -Force
  Remove-PSDrive -Name $unidad -Force
  Write-Host "    escribio y leyo $archivo ($detalle)"

  Write-Host "==> \\$Servidor\$RecursoAjeno con la misma cuenta (debe negarse)"
  $negado = $false
  try {
    New-PSDrive -Name $unidad -PSProvider FileSystem -Root "\\$Servidor\$RecursoAjeno" -Credential $cred | Out-Null
    Get-ChildItem "Microsoft.PowerShell.Core\FileSystem::\\$Servidor\$RecursoAjeno" | Out-Null
  } catch { $negado = $true }
  if (-not $negado) { throw "\\$Servidor\$RecursoAjeno se monto con $Usuario y debia negarse" }
  Write-Host "    negado"
  Write-Host ""
  Write-Host "OK: $env:COMPUTERNAME monto \\$Servidor\$Recurso como $Usuario ($detalle), escribio y leyo; \\$Servidor\$RecursoAjeno se nego."
} finally {
  Remove-Unidad
}
