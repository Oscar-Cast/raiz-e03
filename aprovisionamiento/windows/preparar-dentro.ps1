# Preparacion de un clon de la imagen base (crear-vm.ps1, #70). Corre DENTRO de la VM como SYSTEM,
# en la tarea "RAIZ preparar" que crear-vm.ps1 registra y lanza por guestcontrol.
# Los datos y secretos llegan por las guest properties de VirtualBox (/raiz/*), que el anfitrion
# escribe con TRANSIENT,RDONLYGUEST: viven en memoria, no en el .vbox ni en un disco.
# Responde en /raiz/estado: preparando | listo <ip> | prueba <detalle> | error <motivo>.
# Sin acentos a proposito. El registro (C:\ProgramData\raiz\preparar.log) no lleva secretos.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$dir = 'C:\ProgramData\raiz'
Start-Transcript -Path "$dir\preparar.log" -Append | Out-Null
# VBoxControl.exe: las Guest Additions 7.2 lo ponen en System32 (no en su carpeta de Program Files)
$vbc = "$env:WINDIR\System32\VBoxControl.exe"
if (-not (Test-Path $vbc)) { $vbc = "$env:ProgramFiles\Oracle\VirtualBox Guest Additions\VBoxControl.exe" }

function Get-Propiedad([string]$n) {
  $ErrorActionPreference = 'Continue'   # en PS 5.1, stderr de un programa con 'Stop' corta el script
  $salida = & $vbc --nologo guestproperty get "/raiz/$n" 2>$null
  foreach ($l in $salida) { if ("$l" -match '^Value: (.*)$') { return $Matches[1] } }
  return $null
}
function Set-Estado([string]$v) { $ErrorActionPreference = 'Continue'; & $vbc --nologo guestproperty set /raiz/estado $v 2>&1 | Out-Null }

try {
  Set-Estado 'preparando'
  $modo = Get-Propiedad 'modo'            # dev | lan | prueba
  $nombre = Get-Propiedad 'nombre'
  $github = (Get-Propiedad 'github') -split ' '
  $ipFicha = Get-Propiedad 'ip'
  if (-not $modo -or -not $nombre) { throw 'Faltan /raiz/modo o /raiz/nombre' }
  Write-Host "Modo $modo, nombre $nombre, equipo $env:COMPUTERNAME"

  # 1. Contrasena de 'ansible' (= vault_win_ansible_password). La base trae una temporal que nadie
  #    conoce; en prueba se pone otra aleatoria.
  $clave = Get-Propiedad 'contrasena'
  if (-not $clave) {
    if ($modo -ne 'prueba') { throw 'Falta /raiz/contrasena' }
    $clave = [Convert]::ToBase64String((1..24 | ForEach-Object { [byte](Get-Random -Maximum 256) })) + 'aA1#'
  }
  Set-LocalUser -Name ansible -Password (ConvertTo-SecureString $clave -AsPlainText -Force) -PasswordNeverExpires $true
  $clave = $null
  Write-Host '==> Contrasena de ansible puesta'

  # 2. El mismo scripts/preparar-vm-windows.ps1 que se usa a mano. 'ansible' ya existe (no pregunta)
  #    y el nombre de equipo ya lo puso el primer arranque (no reinicia).
  $preparar = Get-Content -Raw "$dir\preparar-vm-windows.ps1"
  # En prueba el nombre va fuera del inventario (ben-hua-*); el script solo acepta ben-cor-*.
  if ($modo -eq 'prueba') { $preparar = $preparar.Replace("'^ben-cor-(dc|mail|srv)\d{2}$'", "'^ben-(cor|hua)-(dc|mail|srv)\d{2}$'") }
  $param = @{ Nombre = $nombre; UsuariosGitHub = $github }
  if ($ipFicha) { $param.IpFicha = $ipFicha }
  & ([scriptblock]::Create($preparar)) @param
  # SSH en todos los perfiles: sin esto, en una red "Publica" (la NAT, o todas en prueba) no entra
  # nadie hasta que el rol lo abre (lo mismo que hacen los roles active_directory y correo_windows)
  Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -Profile Any -Enabled True

  # 3. Tailscale (solo dev): ya viene instalado en la base, sin estado; aqui se une con su nombre
  $ip = $ipFicha
  if ($modo -eq 'dev') {
    $authkey = Get-Propiedad 'authkey'
    if (-not $authkey) { throw 'Falta /raiz/authkey' }
    Write-Host '==> Tailscale'
    $ts = "$env:ProgramFiles\Tailscale\tailscale.exe"
    if (-not (Test-Path $ts)) { throw 'La base no trae Tailscale (rehazla con crear-base.ps1 -Reconstruir)' }
    Set-Service Tailscale -StartupType Automatic
    Start-Service Tailscale
    for ($i = 0; $i -lt 30; $i++) { $ErrorActionPreference = 'Continue'; & $ts status 2>&1 | Out-Null; if ($LASTEXITCODE -in 0, 1) { break }; Start-Sleep 2 }
    $ErrorActionPreference = 'Stop'
    # La llave va por archivo (file:), no en la linea de comandos: asi no aparece en la lista de
    # procesos de la VM. $dir solo lo leen SYSTEM y Administradores; el archivo se borra siempre.
    $archivoLlave = "$dir\authkey.txt"
    [IO.File]::WriteAllText($archivoLlave, $authkey)
    $authkey = $null
    try {
      # --accept-dns=false: con el DNS de Tailscale deja de resolver el dominio de AD (lo fijan los roles)
      & $ts up "--auth-key=file:$archivoLlave" "--hostname=$nombre" --advertise-tags=tag:raiz --unattended --accept-dns=false
      if ($LASTEXITCODE -ne 0) { throw "tailscale up termino con $LASTEXITCODE" }
    } finally { Remove-Item $archivoLlave -Force -ErrorAction SilentlyContinue }
    $dns = ((& $ts status --json | Out-String | ConvertFrom-Json).Self.DNSName)
    if ($dns -notlike "$nombre.*") { throw "Tailscale la registro como ${dns}: borra la maquina vieja en la consola de Tailscale" }
    $ip = (& $ts ip -4 | Select-Object -First 1)
  }

  # 4. Sin restos del primer arranque (respuestas de sysprep en Panther, SetupComplete.cmd). El
  #    raiz-unattend.xml de la base lleva en claro la clave de un solo uso del Administrador, igual
  #    en todos los clones: se borra aqui.
  Remove-Item 'C:\Windows\Panther\unattend*.xml', 'C:\Windows\Panther\Unattend\*', 'C:\Windows\Setup\Scripts\*',
    'C:\Windows\System32\Sysprep\raiz-unattend.xml' -Force -ErrorAction SilentlyContinue

  $huella = (& "$env:WINDIR\System32\OpenSSH\ssh-keygen.exe" -lf "$env:ProgramData\ssh\ssh_host_ed25519_key.pub") -join ' '
  $ErrorActionPreference = 'Continue'; & $vbc --nologo guestproperty set /raiz/huella $huella 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
  $os = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').InstallationType
  if ($modo -eq 'prueba') { Set-Estado "prueba nombre=$env:COMPUTERNAME os=$os sshd=$((Get-Service sshd).Status)" }
  else { Set-Estado "listo $ip" }
} catch {
  Write-Host "ERROR: $_"
  Set-Estado ("error " + ("$_" -replace '[\r\n]+', ' '))
} finally {
  Unregister-ScheduledTask -TaskName 'RAIZ preparar' -Confirm:$false -ErrorAction SilentlyContinue
  Remove-Item "$dir\*.ps1", "$dir\authkey.txt" -Force -ErrorAction SilentlyContinue
  Stop-Transcript | Out-Null
}
