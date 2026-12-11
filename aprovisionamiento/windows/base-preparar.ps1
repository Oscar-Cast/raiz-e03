# Deja lista la imagen base antes de sysprep (crear-base.ps1, #70). Corre DENTRO de la VM base como
# Administrador, por guestcontrol desde el anfitrion; se puede repetir sin problema.
# La base no debe tener identidad propia: ni llaves de host SSH, ni nodo de Tailscale, ni nombre,
# IP o llaves de GitHub (eso lo pone crear-vm.ps1 en cada clon). Sin acentos a proposito.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

Write-Host '==> OpenSSH Server instalado, sin arrancar (las llaves de host se generan en cada clon)'
$cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*'
if ($cap.State -ne 'Installed') { Add-WindowsCapability -Online -Name $cap.Name | Out-Null }
Stop-Service sshd -ErrorAction SilentlyContinue
Set-Service sshd -StartupType Manual
Remove-Item "$env:ProgramData\ssh\ssh_host_*" -Force -ErrorAction SilentlyContinue

Write-Host '==> Tailscale instalado, sin unirse a la tailnet'
$ts = "$env:ProgramFiles\Tailscale\tailscale.exe"
if (-not (Test-Path $ts)) {
  $msi = "$env:TEMP\tailscale.msi"
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest -UseBasicParsing 'https://pkgs.tailscale.com/stable/tailscale-setup-latest-amd64.msi' -OutFile $msi
  $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList '/i', $msi, '/quiet', '/norestart', 'TS_UNATTENDEDMODE=always'
  if ($p.ExitCode -ne 0) { throw "msiexec de Tailscale termino con $($p.ExitCode)" }
  Remove-Item $msi
}
# El servicio crea su estado (llave de maquina) al arrancar: se borra para que cada clon tenga el suyo
Stop-Service Tailscale -ErrorAction SilentlyContinue
Set-Service Tailscale -StartupType Manual
Remove-Item "$env:ProgramData\Tailscale\*" -Recurse -Force -ErrorAction SilentlyContinue

Write-Host '==> Sin inicio de sesion automatico ni respuestas de la instalacion'
$wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
Set-ItemProperty $wl -Name AutoAdminLogon -Value '0'
Remove-ItemProperty $wl -Name DefaultPassword -ErrorAction SilentlyContinue
Remove-Item 'C:\Windows\Panther\unattend*.xml', 'C:\Windows\Panther\Unattend\*', 'C:\Windows\System32\Sysprep\unattend.xml' -Force -ErrorAction SilentlyContinue

Write-Host '==> Primer arranque de cada clon'
# Respuestas para sysprep: sin preguntas en OOBE. La contrasena del Administrador es aleatoria y nadie
# la conoce (Windows la borra del archivo al usarla): raiz-clon.ps1 pone la de cada clon.
$tirar = [Convert]::ToBase64String((1..24 | ForEach-Object { [byte](Get-Random -Maximum 256) })) + 'aA1#'
$xml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <TimeZone>Central Standard Time (Mexico)</TimeZone>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <InputLocale>es-MX</InputLocale>
      <SystemLocale>es-MX</SystemLocale>
      <UILanguage>es-ES</UILanguage>
      <UserLocale>es-MX</UserLocale>
    </component>
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <UserAccounts>
        <AdministratorPassword><Value>$tirar</Value><PlainText>true</PlainText></AdministratorPassword>
      </UserAccounts>
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <SkipMachineOOBE>true</SkipMachineOOBE>
        <SkipUserOOBE>true</SkipUserOOBE>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>
      <TimeZone>Central Standard Time (Mexico)</TimeZone>
    </component>
  </settings>
</unattend>
"@
$tirar = $null
[IO.File]::WriteAllText('C:\Windows\System32\Sysprep\raiz-unattend.xml', $xml, (New-Object Text.UTF8Encoding $false))

# SetupComplete.cmd: Windows lo corre como SYSTEM al terminar la instalacion de cada clon, antes del
# inicio de sesion. raiz-clon.ps1 toma el nombre y la contrasena temporal del Administrador de las
# guest properties que crear-vm.ps1 escribe (/raiz/nombre, /raiz/admin), renombra y pide un reset.
$scripts = 'C:\Windows\Setup\Scripts'
New-Item -ItemType Directory -Force $scripts | Out-Null
[IO.File]::WriteAllText("$scripts\SetupComplete.cmd",
  "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File %~dp0raiz-clon.ps1 > C:\Windows\Temp\raiz-clon.log 2>&1`r`n",
  (New-Object Text.ASCIIEncoding))
$clon = @'
# Primer arranque de un clon de la base RAIZ (#70). Lo llama SetupComplete.cmd como SYSTEM.
$vbc = "$env:WINDIR\System32\VBoxControl.exe"
function Get-Propiedad([string]$n) {
  foreach ($l in (& $vbc --nologo guestproperty get "/raiz/$n" 2>$null)) { if ("$l" -match '^Value: (.*)$') { return $Matches[1] } }
  return $null
}
$limite = (Get-Date).AddMinutes(20)
while (-not (($nombre = Get-Propiedad 'nombre') -and ($clave = Get-Propiedad 'admin'))) {
  if ((Get-Date) -gt $limite) { Write-Host 'Sin datos del anfitrion en 20 min'; exit 1 }
  Start-Sleep 5
}
$admin = Get-LocalUser | Where-Object { $_.SID.Value -like '*-500' }
Set-LocalUser -InputObject $admin -Password (ConvertTo-SecureString $clave -AsPlainText -Force)
Enable-LocalUser -InputObject $admin
& net.exe user $admin.Name /logonpasswordchg:no | Out-Null
$clave = $null
Write-Host "Contrasena temporal de $($admin.Name) puesta"
if ($env:COMPUTERNAME -ne $nombre.ToUpper()) {
  Rename-Computer -NewName $nombre -Force
  # Sin "shutdown /r": con VirtualBox sobre Hyper-V el apagado de Windows se cuelga. Se baja todo a
  # disco y se le pide al anfitrion un reset (crear-vm.ps1 lo da al ver /raiz/reiniciar = si).
  Write-VolumeCache -DriveLetter C -ErrorAction SilentlyContinue
  & $vbc --nologo guestproperty set /raiz/reiniciar si 2>&1 | Out-Null
  Write-Host "Renombrado a $nombre; pedi reset al anfitrion"
}
'@
[IO.File]::WriteAllText("$scripts\raiz-clon.ps1", $clon, (New-Object Text.ASCIIEncoding))

Remove-Item 'C:\Windows\Temp\*', "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
Write-Host 'RAIZ-OK'
