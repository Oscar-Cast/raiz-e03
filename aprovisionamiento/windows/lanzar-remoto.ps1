<#
.SYNOPSIS
  Llama a crear-vm.ps1 por SSH dentro de la sesión de escritorio de la laptop (#70, #72, opción A).

.DESCRIPTION
  Una conexión SSH a Windows no tiene escritorio, y las VMs Windows de esta laptop deben arrancar
  con ventana (sin ella se congelan: ver README). Este envoltorio:
    1. Guarda los secretos de la sesión SSH (RAIZ_WIN_ANSIBLE_PASSWORD, TS_AUTHKEY) y los
       parámetros en un archivo de %LOCALAPPDATA%\raiz que solo lee el usuario.
    2. Registra una tarea programada "Interactive" (solo corre en la sesión iniciada del usuario,
       aunque esté bloqueada) y la dispara.
    3. La tarea lee el archivo, lo borra y llama a crear-vm.ps1 con esos datos: la VM abre su
       ventana en el escritorio.
    4. Muestra el avance por la conexión SSH, borra la tarea y sale con el código de crear-vm.ps1.
  Requiere la sesión de Windows del usuario iniciada (bloqueada sirve). Los parámetros son los
  mismos de crear-vm.ps1 (interfaz común del #80).

.EXAMPLE
  # desde el orquestador (crear-todo.ps1), con los secretos en el entorno de la sesión SSH:
  ssh fatim@honeyclown "powershell -NoProfile -ExecutionPolicy Bypass -File C:\raiz-e03\aprovisionamiento\windows\lanzar-remoto.ps1 -Nombre ben-cor-dc01"
#>
[CmdletBinding()]
param(
  [ValidatePattern('^ben-(cor|hua)-(dc|mail|srv)[0-9]{2}$')][string]$Nombre,
  [string]$Perfil,
  [switch]$Prueba,
  [ValidateSet('dev', 'lan')][string]$Modo,
  [string]$Puente,
  [int]$MinutosEspera = 180,
  # Uso interno: la tarea programada vuelve a llamar a este script con la carpeta del trabajo
  [string]$Interno
)
$ErrorActionPreference = 'Stop'
$crearVm = Join-Path $PSScriptRoot 'crear-vm.ps1'

# --- Dentro de la sesión de escritorio (lo ejecuta la tarea programada) ---
if ($Interno) {
  $log = Join-Path $Interno 'salida.log'
  $codigo = 1
  try {
    $archivo = Join-Path $Interno 'datos.json'
    $datos = Get-Content -Raw -Encoding UTF8 $archivo | ConvertFrom-Json
    Remove-Item $archivo -Force   # los secretos no se quedan en disco
    $env:RAIZ_WIN_ANSIBLE_PASSWORD = $datos.contrasena
    $env:TS_AUTHKEY = $datos.authkey
    $argumentos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $crearVm, '-Nombre', $datos.Nombre)
    if ($datos.Perfil) { $argumentos += @('-Perfil', $datos.Perfil) }
    if ($datos.Prueba) { $argumentos += '-Prueba' }
    if ($datos.Modo) { $argumentos += @('-Modo', $datos.Modo) }
    if ($datos.Puente) { $argumentos += @('-Puente', $datos.Puente) }
    $ErrorActionPreference = 'Continue'   # en PS 5.1 el stderr de un programa no debe cortar esto
    & powershell.exe @argumentos 2>&1 | ForEach-Object { "$_" } | Out-File -FilePath $log -Append -Encoding utf8
    $codigo = $LASTEXITCODE
  } catch {
    "ERROR en el envoltorio: $_" | Out-File -FilePath $log -Append -Encoding utf8
  } finally {
    $env:RAIZ_WIN_ANSIBLE_PASSWORD = $null; $env:TS_AUTHKEY = $null
    [IO.File]::WriteAllText((Join-Path $Interno 'codigo.txt'), "$codigo")
  }
  exit $codigo
}

# --- Desde la sesión SSH ---
if (-not $Nombre) { throw 'Indica -Nombre <host> (igual que crear-vm.ps1)' }
$usuario = "$env:USERDOMAIN\$env:USERNAME"

$id = '{0:yyyyMMdd-HHmmss}-{1}' -f (Get-Date), $Nombre
$trabajo = Join-Path $env:LOCALAPPDATA "raiz\remoto\$id"
New-Item -ItemType Directory -Force $trabajo | Out-Null
# Solo el usuario (y SYSTEM) leen la carpeta del trabajo
icacls.exe $trabajo /inheritance:r /grant:r "${usuario}:(OI)(CI)F" /grant:r '*S-1-5-18:(OI)(CI)F' | Out-Null

$tarea = "crear $Nombre"
$ruta = '\RAIZ\'
$codigo = 1
try {
  $datos = [ordered]@{
    Nombre = $Nombre; Perfil = $Perfil; Prueba = [bool]$Prueba; Modo = $Modo; Puente = $Puente
    contrasena = "$env:RAIZ_WIN_ANSIBLE_PASSWORD"; authkey = "$env:TS_AUTHKEY"
  }
  [IO.File]::WriteAllText((Join-Path $trabajo 'datos.json'), ($datos | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding $false))
  $datos = $null

  $accion = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument (
    "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Interno `"$trabajo`"")
  # Interactive = corre en la sesión de escritorio ya iniciada, sin guardar la contraseña de Windows
  $principal = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited
  $ajustes = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes ($MinutosEspera + 10)) `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
  Register-ScheduledTask -TaskName $tarea -TaskPath $ruta -Action $accion -Principal $principal -Settings $ajustes -Force | Out-Null
  Start-ScheduledTask -TaskName $tarea -TaskPath $ruta
  Write-Host ("{0:HH:mm:ss} {1}: lanzado en la sesión de escritorio de {2} (tarea {3}{4})" -f (Get-Date), $Nombre, $usuario, $ruta, $tarea)

  $log = Join-Path $trabajo 'salida.log'
  $fin = Join-Path $trabajo 'codigo.txt'
  $limite = (Get-Date).AddMinutes($MinutosEspera)
  $arranque = (Get-Date).AddSeconds(60)
  $leido = 0
  while ($true) {
    if (Test-Path $log) {
      # Se lee compartido: la tarea sigue escribiendo
      $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
      try {
        if ($fs.Length -gt $leido) {
          [void]$fs.Seek($leido, 'Begin')
          $lector = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)
          $nuevo = $lector.ReadToEnd(); $leido = $fs.Length
          if ($nuevo) { Write-Host -NoNewline $nuevo }
        }
      } finally { $fs.Dispose() }
    }
    if (Test-Path $fin) { $codigo = [int](Get-Content -Raw $fin).Trim(); break }
    $estado = (Get-ScheduledTask -TaskName $tarea -TaskPath $ruta).State
    if ($estado -ne 'Running' -and (Get-Date) -gt $arranque -and -not (Test-Path $log)) {
      throw "La tarea no arrancó (estado $estado): la sesión de Windows de $usuario debe estar iniciada (bloqueada sirve)"
    }
    if ((Get-Date) -gt $limite) { throw "TIEMPO: crear-vm.ps1 no terminó en $MinutosEspera min (sigue corriendo en la laptop; ver $log)" }
    Start-Sleep -Seconds 5
  }
} finally {
  Unregister-ScheduledTask -TaskName $tarea -TaskPath $ruta -Confirm:$false -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $trabajo 'datos.json') -Force -ErrorAction SilentlyContinue
}
Write-Host ("{0:HH:mm:ss} {1}: crear-vm.ps1 terminó con código {2}. Registro: {3}" -f (Get-Date), $Nombre, $codigo, (Join-Path $trabajo 'salida.log'))
exit $codigo
