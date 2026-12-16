<#
.SYNOPSIS
  Llama a crear-vm.ps1 por SSH dentro de la sesion de escritorio de la laptop de Abdel (#81, #72).
  Misma interfaz y mismo diseno que aprovisionamiento/windows/lanzar-remoto.ps1 (#96, opcion A).

.DESCRIPTION
  Una conexion SSH a Windows no tiene escritorio (UserInteractive = False). Ahi `vmrun start ... gui`
  no regresa mientras la VM siga encendida: en la prueba del 11-dic la instalacion termino y se
  apago sola, pero el segundo arranque dejo a crear-vm.ps1 esperando para siempre, la VM nunca
  recibio sus datos (se quedo en "esperando") y al cerrar SSH el script murio sin registrar tiempos.
  Este envoltorio:
    1. Toma TS_AUTHKEY de la entrada estandar (-SecretosPorEntrada) o del entorno de la sesion SSH y
       la guarda CIFRADA con DPAPI (solo este usuario en este equipo la descifra), junto con los
       parametros, en %LOCALAPPDATA%\raiz\remoto\<trabajo>, que solo leen el usuario y SYSTEM.
    2. Registra una tarea programada "Interactive" (corre en la sesion iniciada del usuario, aunque
       este bloqueada, sin guardar su contrasena) con nombre unico por lanzamiento, y la dispara.
    3. La tarea lee el archivo, lo borra (tambien si falla) y llama a crear-vm.ps1: la VM abre su
       ventana en el escritorio y sigue viva aunque se cierre la conexion SSH.
    4. Muestra el avance por SSH, borra la tarea y sale con el codigo de crear-vm.ps1.
  Al empezar limpia restos de lanzamientos cortados (tareas detenidas y datos de mas de 10 min).
  Requiere la sesion de Windows de Abdel iniciada (bloqueada sirve).

.PARAMETER SecretosPorEntrada
  Lee los secretos de la entrada estandar, una linea por secreto (TS_AUTHKEY=valor), hasta el fin de
  la entrada. Asi no viajan en el texto del comando SSH. Sin este parametro se toman del entorno.

.EXAMPLE
  # desde el orquestador (crear-todo.ps1):
  printf 'TS_AUTHKEY=%s\n' "$llave" |
    ssh abdel@loki "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\abdel\raiz-e03\aprovisionamiento\vmware\lanzar-remoto.ps1 -Nombre ben-coa-nas01 -SecretosPorEntrada"
.EXAMPLE
  # prueba sin secretos (nombre fuera del inventario):
  ssh abdel@loki "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\abdel\raiz-e03\aprovisionamiento\vmware\lanzar-remoto.ps1 -Nombre ben-hua-nas99 -Perfil ben-coa-nas01 -Prueba"
#>
[CmdletBinding()]
param(
  [ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')][string]$Nombre,
  [ValidatePattern('^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$')][string]$Perfil,
  [switch]$Prueba,
  [ValidateSet('dev', 'lan')][string]$Modo,
  [ValidatePattern('^[A-Za-z0-9-]+$')][string[]]$UsuariosGitHub,
  [ValidatePattern('^[A-Za-z0-9]+$')][string]$RedPuente,
  [switch]$SecretosPorEntrada,
  [int]$MinutosEspera = 120,
  # Uso interno: la tarea programada vuelve a llamar a este script con la carpeta del trabajo
  [string]$Interno
)
$ErrorActionPreference = 'Stop'
$crearVm = Join-Path $PSScriptRoot 'crear-vm.ps1'
$raizRemoto = Join-Path $env:LOCALAPPDATA 'raiz\remoto'
$ruta = '\RAIZ\'

# DPAPI de usuario: el texto cifrado solo lo descifra este mismo usuario en este equipo
function Protect-Texto([string]$t) { if (-not $t) { return '' }; ConvertTo-SecureString $t -AsPlainText -Force | ConvertFrom-SecureString }
function Unprotect-Texto([string]$c) {
  if (-not $c) { return '' }
  $s = ConvertTo-SecureString $c
  $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}

# --- Dentro de la sesion de escritorio (lo ejecuta la tarea programada) ---
if ($Interno) {
  $log = Join-Path $Interno 'salida.log'
  $archivo = Join-Path $Interno 'datos.json'
  $codigo = 1
  try {
    $datos = Get-Content -Raw -Encoding UTF8 $archivo | ConvertFrom-Json
    Remove-Item $archivo -Force   # el secreto no se queda en disco
    $env:TS_AUTHKEY = Unprotect-Texto $datos.authkey
    $argumentos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $crearVm, '-Nombre', $datos.Nombre)
    if ($datos.Perfil) { $argumentos += @('-Perfil', $datos.Perfil) }
    if ($datos.Prueba) { $argumentos += '-Prueba' }
    if ($datos.Modo) { $argumentos += @('-Modo', $datos.Modo) }
    if ($datos.UsuariosGitHub) { $argumentos += @('-UsuariosGitHub', $datos.UsuariosGitHub) }
    if ($datos.RedPuente) { $argumentos += @('-RedPuente', $datos.RedPuente) }
    $datos = $null
    $ErrorActionPreference = 'Continue'   # en PS 5.1 el stderr de un programa no debe cortar esto
    # Se espera al PROCESO, no al fin de su salida: con '& powershell.exe ... | Out-File' el envoltorio
    # se quedaba esperando aunque crear-vm.ps1 ya hubiera terminado, porque un proceso que este lanza y
    # que sigue vivo (vmware-vmx al encender la VM) hereda la salida y nunca la cierra (#133, hv01 el
    # 15-dic). La salida del hijo va a un archivo y se copia a salida.log mientras corre.
    $hijo = Join-Path $Interno 'hijo.log'; $hijoErr = Join-Path $Interno 'hijo-err.log'
    $lista = $argumentos | ForEach-Object { if ("$_" -match '\s') { '"' + $_ + '"' } else { "$_" } }
    $p = Start-Process powershell.exe -ArgumentList $lista -RedirectStandardOutput $hijo -RedirectStandardError $hijoErr -WindowStyle Hidden -PassThru
    $null = $p.Handle   # PS 5.1: sin tomar el handle, ExitCode queda vacío al terminar
    $copiado = 0
    $copiar = {
      if (-not (Test-Path $hijo)) { return }
      $fs = [IO.File]::Open($hijo, 'Open', 'Read', 'ReadWrite')
      try {
        if ($fs.Length -gt $copiado) {
          [void]$fs.Seek($copiado, 'Begin')
          $nuevo = (New-Object IO.StreamReader($fs, [Console]::OutputEncoding)).ReadToEnd()
          $script:copiado = $fs.Length
          if ($nuevo) { [IO.File]::AppendAllText($log, $nuevo, [Text.Encoding]::UTF8) }
        }
      } finally { $fs.Dispose() }
    }
    while (-not $p.WaitForExit(2000)) { & $copiar }
    & $copiar
    if ((Test-Path $hijoErr) -and (Get-Item $hijoErr).Length) { [IO.File]::AppendAllText($log, [IO.File]::ReadAllText($hijoErr, [Console]::OutputEncoding), [Text.Encoding]::UTF8) }
    $codigo = $p.ExitCode
  } catch {
    "ERROR en el envoltorio: $_" | Out-File -FilePath $log -Append -Encoding utf8
  } finally {
    Remove-Item $archivo -Force -ErrorAction SilentlyContinue
    $env:TS_AUTHKEY = $null
    [IO.File]::WriteAllText((Join-Path $Interno 'codigo.txt'), "$codigo")
  }
  exit $codigo
}

# --- Desde la sesion SSH (o cualquier otra) ---
if (-not $Nombre) { throw 'Indica -Nombre <host> (igual que crear-vm.ps1)' }
# Por OpenSSH, USERDOMAIN vale WORKGROUP (no el nombre del equipo) y "WORKGROUP\abdel" no existe:
# icacls fallaba con 1332 (prueba conjunta del 14-dic). La identidad del proceso da el nombre real
# (LOKI\abdel) tambien por SSH, y el SID no depende de nombres.
$yo = [Security.Principal.WindowsIdentity]::GetCurrent()
$usuario = $yo.Name
$sid = $yo.User.Value

# Restos de lanzamientos cortados (Ctrl+C o corte de SSH antes del finally)
Get-ScheduledTask -TaskPath $ruta -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'crear *' -and $_.State -ne 'Running' } |
  ForEach-Object { Unregister-ScheduledTask -TaskName $_.TaskName -TaskPath $ruta -Confirm:$false -ErrorAction SilentlyContinue }
Get-ChildItem $raizRemoto -Recurse -Filter datos.json -ErrorAction SilentlyContinue |
  Where-Object { $_.LastWriteTime -lt (Get-Date).AddMinutes(-10) } | Remove-Item -Force -ErrorAction SilentlyContinue

# Secreto: por la entrada estandar (no viaja en el texto del comando SSH) o del entorno
$authkey = "$env:TS_AUTHKEY"
if ($SecretosPorEntrada) {
  $authkey = ''
  foreach ($linea in ([Console]::In.ReadToEnd() -split "`r?`n")) {
    if ($linea -match '^TS_AUTHKEY=(.*)$') { $authkey = $Matches[1] }
  }
}

# Nombre unico por lanzamiento: dos lanzamientos del mismo host no chocan
$id = '{0:yyyyMMdd-HHmmss}-{1}-{2}' -f (Get-Date), $Nombre, ([guid]::NewGuid().ToString('N').Substring(0, 6))
$trabajo = Join-Path $raizRemoto $id
New-Item -ItemType Directory -Force $trabajo | Out-Null
# Solo el usuario (y SYSTEM) leen la carpeta del trabajo; si no se pueden fijar los permisos, no sigue
icacls.exe $trabajo /inheritance:r /grant:r "*${sid}:(OI)(CI)F" /grant:r '*S-1-5-18:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { Remove-Item $trabajo -Recurse -Force -ErrorAction SilentlyContinue; throw "icacls no pudo restringir $trabajo (codigo $LASTEXITCODE)" }

$tarea = "crear $id"
$log = Join-Path $trabajo 'salida.log'
$leido = 0
function Show-Avance {
  if (-not (Test-Path $log)) { return }
  # Se lee compartido: la tarea sigue escribiendo
  $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
  try {
    if ($fs.Length -gt $script:leido) {
      [void]$fs.Seek($script:leido, 'Begin')
      $nuevo = (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)).ReadToEnd()
      $script:leido = $fs.Length
      if ($nuevo) { Write-Host -NoNewline $nuevo }
    }
  } finally { $fs.Dispose() }
}

$codigo = 1
try {
  $datos = [ordered]@{
    Nombre = $Nombre; Perfil = $Perfil; Prueba = [bool]$Prueba; Modo = $Modo
    UsuariosGitHub = ($UsuariosGitHub -join ','); RedPuente = $RedPuente
    authkey = (Protect-Texto $authkey)
  }
  $authkey = $null
  [IO.File]::WriteAllText((Join-Path $trabajo 'datos.json'), ($datos | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding $false))
  $datos = $null

  $accion = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument (
    "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Interno `"$trabajo`"")
  # Interactive = corre en la sesion de escritorio ya iniciada, sin guardar la contrasena de Windows
  $principal = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited
  $ajustes = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes ($MinutosEspera + 10)) `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
  Register-ScheduledTask -TaskName $tarea -TaskPath $ruta -Action $accion -Principal $principal -Settings $ajustes -Force | Out-Null
  Start-ScheduledTask -TaskName $tarea -TaskPath $ruta
  Write-Host ("{0:HH:mm:ss} {1}: lanzado en la sesion de escritorio de {2} (tarea {3}{4})" -f (Get-Date), $Nombre, $usuario, $ruta, $tarea)

  $fin = Join-Path $trabajo 'codigo.txt'
  $limite = (Get-Date).AddMinutes($MinutosEspera)
  $arranque = (Get-Date).AddSeconds(60)
  while ($true) {
    Show-Avance
    if (Test-Path $fin) { $codigo = [int](Get-Content -Raw $fin).Trim(); break }
    $estado = (Get-ScheduledTask -TaskName $tarea -TaskPath $ruta).State
    if ($estado -ne 'Running' -and (Get-Date) -gt $arranque -and -not (Test-Path $log)) {
      throw "La tarea no arranco (estado $estado): la sesion de Windows de $usuario debe estar iniciada (bloqueada sirve)"
    }
    if ((Get-Date) -gt $limite) { throw "TIEMPO: crear-vm.ps1 no termino en $MinutosEspera min (sigue corriendo en la laptop; ver $log)" }
    Start-Sleep -Seconds 5
  }
  Start-Sleep -Milliseconds 500
  Show-Avance   # el final del registro, que suele traer el error
} finally {
  Unregister-ScheduledTask -TaskName $tarea -TaskPath $ruta -Confirm:$false -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $trabajo 'datos.json') -Force -ErrorAction SilentlyContinue
}
Write-Host ("{0:HH:mm:ss} {1}: crear-vm.ps1 termino con codigo {2}. Registro: {3}" -f (Get-Date), $Nombre, $codigo, $log)
exit $codigo
