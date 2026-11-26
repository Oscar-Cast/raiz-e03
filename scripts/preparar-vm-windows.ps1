# Prepara una VM Windows Server 2025 recién instalada para que el orquestador la administre.
# Ejecutar DENTRO de la VM en PowerShell como Administrador:
#
#   Set-ExecutionPolicy -Scope Process Bypass
#   .\preparar-vm-windows.ps1 -Nombre ben-cor-dc01 -UsuariosGitHub usuario-orquestador,usuario-fatima
#
# MODO LAN (misma red): agrega -IpFicha 10.10.49.10 y la VM necesita un 2.º adaptador en modo Puente.
#   .\preparar-vm-windows.ps1 -Nombre ben-cor-dc01 -UsuariosGitHub a,b -IpFicha 10.10.49.10
#
# MODO TAILSCALE: después instala Tailscale (https://tailscale.com/download/windows) e inicia sesión con:
#   tailscale up --authkey=<llave> --hostname=ben-cor-dc01 --advertise-tags=tag:raiz
param(
  [Parameter(Mandatory)] [ValidatePattern('^ben-cor-(dc|mail|srv)\d{2}$')] [string]$Nombre,
  [Parameter(Mandatory)] [string[]]$UsuariosGitHub,
  [string]$IpFicha,
  [string]$Adaptador
)
$ErrorActionPreference = 'Stop'

Write-Host "==> OpenSSH Server"
$cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*'
if ($cap.State -ne 'Installed') { Add-WindowsCapability -Online -Name $cap.Name | Out-Null }
Set-Service sshd -StartupType Automatic
Start-Service sshd
New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell `
  -Value 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -PropertyType String -Force | Out-Null
if (-not (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server' -Enabled True `
    -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
}

Write-Host "==> Usuario local 'ansible' (administrador)"
if (-not (Get-LocalUser -Name ansible -ErrorAction SilentlyContinue)) {
  $pw = Read-Host -AsSecureString "Contraseña para el usuario local 'ansible' (guárdala en el vault)"
  New-LocalUser -Name ansible -Password $pw -PasswordNeverExpires | Out-Null
  Add-LocalGroupMember -Group Administrators -Member ansible
}

Write-Host "==> Llaves SSH de GitHub"
$keys = foreach ($u in $UsuariosGitHub) { (Invoke-WebRequest -UseBasicParsing "https://github.com/$u.keys").Content }
$akf = 'C:\ProgramData\ssh\administrators_authorized_keys'
Set-Content -Path $akf -Value ($keys -join "`n") -Encoding ascii
icacls.exe $akf /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null

if ($IpFicha) {
  Write-Host "==> IP de la ficha $IpFicha/16 en el adaptador puente"
  if (-not $Adaptador) {
    $Adaptador = (Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | Sort-Object ifIndex | Select-Object -Skip 1 -First 1).Name
  }
  if (-not $Adaptador) { throw "No encontré un segundo adaptador. Agrega uno en modo Puente o usa -Adaptador." }
  Get-NetIPAddress -InterfaceAlias $Adaptador -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
  New-NetIPAddress -InterfaceAlias $Adaptador -IPAddress $IpFicha -PrefixLength 16 | Out-Null
  Set-NetConnectionProfile -InterfaceAlias $Adaptador -NetworkCategory Private -ErrorAction SilentlyContinue
  # Permitir ping entre VMs del laboratorio
  Enable-NetFirewallRule -Name 'FPS-ICMP4-ERQ-In*' -ErrorAction SilentlyContinue
}

Write-Host "==> Nombre de equipo: $Nombre"
if ($env:COMPUTERNAME -ne $Nombre.ToUpper()) {
  Rename-Computer -NewName $Nombre -Force
  Write-Host "Reinicia la VM$(if (-not $IpFicha) {', instala Tailscale'}) y avisa en el issue de arranque."
} else {
  Write-Host "Listo$(if (-not $IpFicha) {'. Instala Tailscale'}) y avisa en el issue de arranque."
}
