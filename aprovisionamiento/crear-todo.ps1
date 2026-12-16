<#
.SYNOPSIS
  Punto de entrada único para CREAR toda la infraestructura desde un entorno vacío (#72, condición
  de aprobación 1). Corre en la laptop del orquestador.

.DESCRIPTION
  Fases (cada una mide su tiempo; se detiene en la primera falla y dice cómo retomar):
    1. revisar   secretos, llave del nodo de control, SSH a las otras laptops y que no existan las VMs.
    2. remotas   en paralelo, por SSH: lanzar-remoto.ps1 en la laptop de Abdel (hv01, Coatepec) y en
                 la de Fátima (dc01 y luego mail01), en el orden de laptops.psd1. En la de Fátima, una
                 a la vez (UnaALaVez): crea dc01, la apaga, crea mail01 y vuelve a encender dc01.
    3. ctl01     virtualbox/crear-vm.ps1 -Nombre hq-xal-ctl01, copia su llave y corre
                 ctl01/preparar-ctl01.sh (herramientas, repositorio, .vault_pass, colecciones).
    4. azure     az login --use-device-code (con permiso de Graph) en ctl01 si falta el token de ARM o el de Graph.
    5. locales   virtualbox/crear-vm.ps1 para mon01, ldap01 e idp01.
    6. esperar   a que terminen las VMs de las otras laptops.
    7. make      en ctl01: make crear (nube con Terraform, tailnet, esperar las 12, aplicar, aplicar
                 otra vez con changed=0 y verificar-servicios).

  Secretos: de variables de entorno o, si faltan, se preguntan al empezar (no se escriben en disco ni
  en líneas de comandos; viajan por la entrada estándar de ssh):
    RAIZ_VM_CONTRASENA          usuario de las VMs Debian de esta laptop (instalación y sudo)
    TS_AUTHKEY                  authkey reutilizable con tag:raiz
    RAIZ_WIN_ANSIBLE_PASSWORD   usuario ansible de las Windows (= vault_win_ansible_password)
    RAIZ_VAULT_PASS             contraseña del vault (se guarda como .vault_pass en ctl01)
  Requisitos que no son VMs (no se destruyen): ISO de Debian 13 en Descargas, ISOs de Abdel
  (construir-isos.sh), imágenes base Windows de Fátima (crear-base.ps1), la llave del nodo de control
  en %USERPROFILE%\.ssh\raiz-ctl01_ed25519 (destruir-todo.ps1 la respalda) y el repositorio en main
  en las tres laptops. Antes, la tailnet sin los nodos viejos (destruir-todo.ps1 los quita).

  Registro y tiempos: %USERPROFILE%\raiz-crear\<fecha>\ (un .log por laptop y tiempos.csv).

.PARAMETER Desde
  Retoma desde una fase (remotas|ctl01|azure|locales|esperar|make). Con -Desde make solo corre make crear.
.PARAMETER Solo
  Solo esas laptops en la fase remotas (abdel, fatima).
.PARAMETER SoloRemotas
  Solo revisar, remotas y esperar, para repetir una laptop que falló sin tocar lo local (ctl01 y las
  demás ya existen). Después: crear-todo.ps1 -Desde make. Ejemplo: -SoloRemotas -Solo fatima

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\crear-todo.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\crear-todo.ps1 -Desde make
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\crear-todo.ps1 -SoloRemotas -Solo fatima
#>
[CmdletBinding()]
param(
  [ValidateSet('remotas', 'ctl01', 'azure', 'locales', 'esperar', 'make')][string]$Desde = 'remotas',
  [ValidateSet('abdel', 'fatima')][string[]]$Solo = @('abdel', 'fatima'),
  [switch]$SoloRemotas,
  [ValidateSet('dev', 'lan')][string]$Entorno = 'dev',
  [string]$Rama = 'main',
  [string]$LlaveCtl = (Join-Path $env:USERPROFILE '.ssh\raiz-ctl01_ed25519'),
  [string]$Usuario = 'cosa'
)
$ErrorActionPreference = 'Stop'
$raiz = Resolve-Path (Join-Path $PSScriptRoot '..')
$laptops = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'laptops.psd1')
$vbm = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$sello = Get-Date -Format 'yyyyMMdd-HHmmss'
$registros = Join-Path $env:USERPROFILE "raiz-crear\$sello"
New-Item -ItemType Directory -Force $registros | Out-Null
$csv = Join-Path $registros 'tiempos.csv'
[IO.File]::WriteAllText($csv, "fecha,fase,segundos,resultado`n", (New-Object Text.UTF8Encoding $false))
$total = [Diagnostics.Stopwatch]::StartNew()
$fases = @('remotas', 'ctl01', 'azure', 'locales', 'esperar', 'make')
$activa = $false
$ctl = 'hq-xal-ctl01'; $puertoCtl = 2222
$sshCtl = @('-o', 'BatchMode=yes', '-o', 'ServerAliveInterval=30', '-p', "$puertoCtl", "$Usuario@127.0.0.1")
$locales = @($laptops.orquestador.Vms | Where-Object { $_ -ne $ctl })

function Invoke-Nativo([scriptblock]$b) { $ErrorActionPreference = 'Continue'; & $b }
function Get-Secreto([string]$nombre, [string]$pregunta) {
  $v = [Environment]::GetEnvironmentVariable($nombre, 'Process')
  if (-not $v) {
    $s = Read-Host -AsSecureString $pregunta
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { $v = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
  }
  if (-not $v) { throw "Falta $nombre" }
  [Environment]::SetEnvironmentVariable($nombre, $v, 'Process')   # solo este proceso y sus hijos
  $v
}
# ssh con texto por la entrada estándar (solo "\n") y la salida a la consola
function Invoke-SshEntrada([string[]]$argumentos, [string]$entrada) {
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = (Get-Command ssh).Source
  $psi.Arguments = ($argumentos -join ' ')
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $p = [Diagnostics.Process]::Start($psi)
  $p.StandardInput.Write($entrada); $p.StandardInput.Close()
  $p.WaitForExit(); $p.ExitCode
}
function Set-Fase([string]$fase, [scriptblock]$bloque) {
  if ($fase -eq $Desde) { $script:activa = $true }
  if (-not $script:activa) { Write-Host "(salto la fase $fase)"; return }
  if ($SoloRemotas -and $fase -notin @('remotas', 'esperar')) { Write-Host "(salto la fase ${fase}: -SoloRemotas)"; return }
  Write-Host ("`n=== {0:HH:mm:ss} fase {1}" -f (Get-Date), $fase) -ForegroundColor Cyan
  $reloj = [Diagnostics.Stopwatch]::StartNew(); $resultado = 'ok'
  try { & $bloque } catch { $resultado = 'error'; throw } finally {
    $s = [math]::Round($reloj.Elapsed.TotalSeconds)
    [IO.File]::AppendAllText($csv, "$(Get-Date -Format s),$fase,$s,$resultado`n", (New-Object Text.UTF8Encoding $false))
    if ($resultado -ne 'ok') {
      Write-Host "Falló la fase '$fase'. Corrige y retoma con: crear-todo.ps1 -Desde $fase" -ForegroundColor Red
    }
  }
}

# --- 1. revisar (siempre) ---
Write-Host ("=== {0:HH:mm:ss} revisar (registro en {1})" -f (Get-Date), $registros) -ForegroundColor Cyan
if (-not (Test-Path $LlaveCtl)) { throw "Falta la llave del nodo de control en $LlaveCtl (destruir-todo.ps1 la respalda)" }
if ($SoloRemotas -and $Desde -ne 'remotas') { throw '-SoloRemotas empieza siempre en la fase remotas: quita -Desde' }
$i = [array]::IndexOf($fases, $Desde)
$haceLocal = -not $SoloRemotas
$necesita = @{}
if ($i -le [array]::IndexOf($fases, 'remotas')) { $necesita.TS_AUTHKEY = 1; $necesita.RAIZ_WIN_ANSIBLE_PASSWORD = 1 }
if ($haceLocal -and $i -le [array]::IndexOf($fases, 'locales')) { $necesita.TS_AUTHKEY = 1; $necesita.RAIZ_VM_CONTRASENA = 1 }
if ($haceLocal -and $i -le [array]::IndexOf($fases, 'ctl01')) { $necesita.RAIZ_VAULT_PASS = 1 }
if ($necesita.RAIZ_VM_CONTRASENA) { Get-Secreto 'RAIZ_VM_CONTRASENA' 'Contraseña del usuario de las VMs Debian' | Out-Null }
if ($necesita.TS_AUTHKEY) {
  if ((Get-Secreto 'TS_AUTHKEY' 'Authkey de Tailscale (tskey-auth-..., reutilizable, tag:raiz)') -notlike 'tskey-*') { throw 'TS_AUTHKEY debe empezar con tskey-' }
}
if ($necesita.RAIZ_WIN_ANSIBLE_PASSWORD) { Get-Secreto 'RAIZ_WIN_ANSIBLE_PASSWORD' 'Contraseña del usuario ansible de las Windows' | Out-Null }
if ($necesita.RAIZ_VAULT_PASS) { Get-Secreto 'RAIZ_VAULT_PASS' 'Contraseña del vault' | Out-Null }

if ($i -le [array]::IndexOf($fases, 'remotas')) {
  # El commit de origin/<rama> que se espera en las tres laptops (esta sí tiene credenciales de GitHub)
  Invoke-Nativo { & git -C $raiz fetch -q origin $Rama 2>$null } | Out-Null
  $esperado = "$(Invoke-Nativo { & git -C $raiz rev-parse "origin/$Rama" 2>$null })".Trim()
  foreach ($l in $Solo) {
    $c = $laptops[$l]
    $rama_ = "$(Invoke-Nativo { & ssh -o BatchMode=yes -o ConnectTimeout=15 $c.Ssh "git -C $($c.Repo) branch --show-current" 2>$null })".Trim()
    if ($LASTEXITCODE -ne 0) { throw "No entro por SSH a $($c.Ssh) ($l): revisa Tailscale y su OpenSSH" }
    $commit = "$(Invoke-Nativo { & ssh -o BatchMode=yes $c.Ssh "git -C $($c.Repo) rev-parse HEAD" 2>$null })".Trim()
    if ($rama_ -ne $Rama) { throw "El repositorio de $l ($($c.Repo)) está en '$rama_', no en ${Rama}: que haga git switch $Rama; git pull" }
    if ($esperado -and $commit -ne $esperado) {
      throw "El repositorio de $l está en $($commit.Substring(0, 7)) y origin/$Rama en $($esperado.Substring(0, 7)): que haga git pull en su escritorio"
    }
    # Que no existan ya sus VMs: si no, crear-vm.ps1 se detiene tarde (en la fase esperar)
    $nombres = ($c.Vms | ForEach-Object { "'$_'" }) -join ','
    $codigo = "`$ProgressPreference = 'SilentlyContinue'; " + $(if ($c.Crear -eq 'vmware') {
        "@($nombres) | Where-Object { Test-Path (Join-Path `$env:USERPROFILE ('Documents\Virtual Machines\raiz\' + `$_ + '\' + `$_ + '.vmx')) }"
      } else {
        "`$v = & (Join-Path `$env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe') list vms; @($nombres) | Where-Object { `$v -match ('^""' + [regex]::Escape(`$_) + '"" ') }"
      })
    $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($codigo))
    $hay = @(Invoke-Nativo { & ssh -o BatchMode=yes $c.Ssh "powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand $b64" 2>$null } |
      ForEach-Object { "$_".Trim() } | Where-Object { $_ -in $c.Vms })
    if ($hay) {
      # Solo esas VMs: destruir-todo.ps1 borraría todo, también la nube (revisión de Fátima)
      throw ("Ya existen en la laptop de ${l}: $($hay -join ', '). Si son restos de una corrida que falló, bórralas solo " +
        "a ellas en esa laptop: .\aprovisionamiento\$($c.Destruir)\destruir-vm.ps1 -Nombre <vm> (y quítalas de la tailnet: " +
        "scripts/tailscale-borrar.sh <vm> en ctl01). Luego retoma con -SoloRemotas -Solo $l.")
    }
  }
}
if ($haceLocal -and $i -le [array]::IndexOf($fases, 'locales')) {
  $existentes = & $vbm list vms
  $revisar = if ($i -le [array]::IndexOf($fases, 'ctl01')) { $laptops.orquestador.Vms } else { $locales }
  foreach ($v in $revisar) {
    if ($existentes -match "^`"$([regex]::Escape($v))`" ") {
      throw ("Ya existe la VM $v en esta laptop. Si quedó a medias, bórrala solo a ella: " +
        ".\aprovisionamiento\virtualbox\destruir-vm.ps1 -Nombre $v (y quítala de la tailnet). Si ya está bien, retoma con -Desde <fase siguiente>.")
    }
  }
}

$trabajos = @()
try {
  # --- 2. remotas: un trabajo por laptop, en paralelo con lo local ---
  Set-Fase 'remotas' {
    foreach ($l in $Solo) {
      $c = $laptops[$l]
      $entrada = ($c.Secretos | ForEach-Object { "$_=$([Environment]::GetEnvironmentVariable($_, 'Process'))" }) -join "`n"
      $log = Join-Path $registros "$l.log"
      Write-Host "  $l ($($c.Ssh)): $($c.Vms -join ', ')  → registro $log"
      $script:trabajos += Start-Job -Name $l -ArgumentList $c, $entrada, $log, $csv -ScriptBlock {
        param($c, $entrada, $log, $csv)
        # Corre PowerShell en esa laptop sin líos de comillas (su shell de SSH puede ser cmd o PowerShell)
        function Invoke-Remoto([string]$codigo) {
          $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ProgressPreference = 'SilentlyContinue'; $codigo"))
          $ErrorActionPreference = 'Continue'
          & ssh -o BatchMode=yes -o ServerAliveInterval=30 $c.Ssh "powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand $b64" 2>&1 |
            Where-Object { "$_" -notmatch 'post-quantum|store now|upgraded|openssh.com/pq' } | ForEach-Object { "$_" }
        }
        $vbmRemoto = "(Join-Path `$env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe')"
        $creadas = @()
        foreach ($vm in $c.Vms) {
          if ($c.UnaALaVez -and $creadas) {
            # Apaga la anterior antes de crear la siguiente: ACPI y, si no responde en 60 s, poweroff. Windows
            # Server sin sesión iniciada ignora el botón (directiva "apagar sin iniciar sesión" desactivada);
            # la VM aún no tiene AD ni datos, así que el poweroff no tiene riesgo práctico.
            $prev = $creadas[-1]
            Invoke-Remoto @"
`$vbm = $vbmRemoto
function Corre { [bool]((& `$vbm list runningvms) -match '^"$prev" ') }
if (Corre) {
  & `$vbm controlvm $prev acpipowerbutton 2>`$null | Out-Null
  `$limite = (Get-Date).AddSeconds(60)
  while ((Corre) -and (Get-Date) -lt `$limite) { Start-Sleep -Seconds 5 }
  if (Corre) { & `$vbm controlvm $prev poweroff 2>`$null | Out-Null; Start-Sleep -Seconds 5 }
}
if (Corre) { 'sigue encendida'; exit 1 } else { 'apagada $prev para crear $vm'; exit 0 }
"@ | ForEach-Object { [IO.File]::AppendAllText($log, "$_`n") }
            if ($LASTEXITCODE -ne 0) { throw "No pude apagar $prev antes de crear $vm (ver $log)" }
          }
          $reloj = [Diagnostics.Stopwatch]::StartNew()
          [IO.File]::AppendAllText($log, ("`n=== {0:HH:mm:ss} {1}`n" -f (Get-Date), $vm))
          $remoto = "powershell -NoProfile -ExecutionPolicy Bypass -File $($c.Repo)\aprovisionamiento\$($c.Crear)\lanzar-remoto.ps1 -Nombre $vm -SecretosPorEntrada"
          $psi = New-Object Diagnostics.ProcessStartInfo
          $psi.FileName = "$env:SystemRoot\System32\cmd.exe"
          $psi.Arguments = "/c ssh -o BatchMode=yes -o ServerAliveInterval=30 $($c.Ssh) $remoto >> `"$log`" 2>&1"
          $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.CreateNoWindow = $true
          $p = [Diagnostics.Process]::Start($psi)
          $p.StandardInput.Write("$entrada`n"); $p.StandardInput.Close()
          $p.WaitForExit()
          $s = [math]::Round($reloj.Elapsed.TotalSeconds)
          $res = if ($p.ExitCode -eq 0) { 'ok' } else { "error $($p.ExitCode)" }
          [IO.File]::AppendAllText($csv, "$(Get-Date -Format s),vm $vm,$s,$res`n")
          if ($p.ExitCode -ne 0) { throw "$vm terminó con código $($p.ExitCode) (ver $log)" }
          "$vm lista en $s s"
          $creadas += $vm
        }
        if ($c.UnaALaVez) {
          # Enciende otra vez las anteriores, con ventana, dentro de la sesión de escritorio (tarea Interactive)
          foreach ($vm in ($creadas | Select-Object -SkipLast 1)) {
            Invoke-Remoto @"
`$vbm = $vbmRemoto
`$tarea = 'encender $vm'; `$ruta = '\RAIZ\'
`$usuario = [Security.Principal.WindowsIdentity]::GetCurrent().Name
`$accion = New-ScheduledTaskAction -Execute `$vbm -Argument 'startvm $vm --type gui'
`$principal = New-ScheduledTaskPrincipal -UserId `$usuario -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName `$tarea -TaskPath `$ruta -Action `$accion -Principal `$principal -Force | Out-Null
Start-ScheduledTask -TaskName `$tarea -TaskPath `$ruta
`$limite = (Get-Date).AddMinutes(2)
while (-not ((& `$vbm list runningvms) -match '^"$vm" ') -and (Get-Date) -lt `$limite) { Start-Sleep -Seconds 3 }
Unregister-ScheduledTask -TaskName `$tarea -TaskPath `$ruta -Confirm:`$false -ErrorAction SilentlyContinue
if ((& `$vbm list runningvms) -match '^"$vm" ') { 'encendida otra vez $vm'; exit 0 } else { 'no arrancó $vm'; exit 1 }
"@ | ForEach-Object { [IO.File]::AppendAllText($log, "$_`n") }
            if ($LASTEXITCODE -ne 0) { throw "No pude volver a encender $vm (ver $log); enciéndela a mano con ventana" }
            "$vm encendida otra vez"
          }
        }
      }
    }
  }

  # --- 3. ctl01 ---
  Set-Fase 'ctl01' {
    & (Join-Path $PSScriptRoot 'virtualbox\crear-vm.ps1') -Nombre $ctl -Modo $Entorno -Usuario $Usuario
    Invoke-Nativo { & ssh @sshCtl 'install -d -m 700 ~/.ssh' }
    Invoke-Nativo { & scp -q -o BatchMode=yes -P $puertoCtl $LlaveCtl "$Usuario@127.0.0.1:.ssh/id_ed25519" }
    if ($LASTEXITCODE -ne 0) { throw 'No pude copiar la llave del nodo de control' }
    if (Test-Path "$LlaveCtl.pub") { Invoke-Nativo { & scp -q -o BatchMode=yes -P $puertoCtl "$LlaveCtl.pub" "$Usuario@127.0.0.1:.ssh/id_ed25519.pub" } }
    Invoke-Nativo { & scp -q -o BatchMode=yes -P $puertoCtl (Join-Path $PSScriptRoot 'ctl01\preparar-ctl01.sh') "$Usuario@127.0.0.1:preparar-ctl01.sh" }
    if ($LASTEXITCODE -ne 0) { throw 'No pude copiar preparar-ctl01.sh' }
    $codigo = Invoke-SshEntrada ($sshCtl + "RAMA=$Rama bash preparar-ctl01.sh") ("$env:RAIZ_VM_CONTRASENA`n$env:RAIZ_VAULT_PASS`n")
    if ($codigo -ne 0) { throw "preparar-ctl01.sh terminó con código $codigo" }
    [Environment]::SetEnvironmentVariable('RAIZ_VAULT_PASS', $null, 'Process')
  }

  # --- 4. azure (interactivo) ---
  Set-Fase 'azure' {
    # Terraform (azurerm) necesita un token de ARM y otro de Microsoft Graph; con MFA el de Graph se pide
    # aparte (AADSTS50076). az account show no basta: se piden los dos tokens.
    $tokens = 'az account get-access-token -o none && az account get-access-token --resource-type ms-graph -o none'
    Invoke-Nativo { & ssh -o BatchMode=yes -p $puertoCtl "$Usuario@127.0.0.1" $tokens 2>$null }
    if ($LASTEXITCODE -ne 0) {
      Write-Host 'Inicia sesión en Azure: abre el enlace, escribe el código y elige la cuenta del equipo.' -ForegroundColor Yellow
      & ssh -t -p $puertoCtl "$Usuario@127.0.0.1" 'az login --use-device-code --scope https://graph.microsoft.com//.default -o none'
      if ($LASTEXITCODE -ne 0) { throw 'az login no terminó bien' }
      Invoke-Nativo { & ssh -o BatchMode=yes -p $puertoCtl "$Usuario@127.0.0.1" $tokens 2>$null }
      if ($LASTEXITCODE -ne 0) { throw 'Después del az login sigue sin haber token de ARM o de Graph' }
    }
  }

  # --- 5. locales ---
  Set-Fase 'locales' {
    foreach ($v in $locales) {
      & (Join-Path $PSScriptRoot 'virtualbox\crear-vm.ps1') -Nombre $v -Modo $Entorno -Usuario $Usuario
    }
  }

  # --- 6. esperar a las otras laptops ---
  Set-Fase 'esperar' {
    if ($trabajos.Count -eq 0) { Write-Host '  (no hay trabajos remotos en esta corrida)'; return }
    Write-Host "  esperando a: $($trabajos.Name -join ', ') (avance en los .log de $registros)"
    $trabajos | Wait-Job | Out-Null
    $fallas = @()
    foreach ($t in $trabajos) {
      $salida = Receive-Job $t -ErrorAction SilentlyContinue -ErrorVariable errores
      $salida | ForEach-Object { Write-Host "  $($t.Name): $_" }
      if ($t.State -ne 'Completed' -or $errores) {
        $fallas += $t.Name
        Write-Host "  $($t.Name): FALLÓ: $($errores -join ' ')" -ForegroundColor Red
      }
    }
    if ($fallas) { throw "Falló la creación en: $($fallas -join ', '). Revisa su .log, borra solo la VM a medias en esa laptop (destruir-vm.ps1 -Nombre <vm>) y retoma con -SoloRemotas -Solo $($fallas -join ','); después -Desde make" }
  }

  # --- 7. make crear en ctl01 ---
  Set-Fase 'make' {
    $creados = ($laptops.Values | ForEach-Object { $_.Vms }) -join ' '
    & ssh -t -o ServerAliveInterval=30 -p $puertoCtl "$Usuario@127.0.0.1" "cd ~/raiz-e03 && export PATH=`$HOME/.local/bin:`$PATH && make crear ENTORNO=$Entorno CREADOS='$creados'"
    if ($LASTEXITCODE -ne 0) { throw "make crear terminó con código $LASTEXITCODE (retoma dentro de ctl01 con DESDE=<fase>)" }
  }
} finally {
  foreach ($n in 'RAIZ_VM_CONTRASENA', 'TS_AUTHKEY', 'RAIZ_WIN_ANSIBLE_PASSWORD', 'RAIZ_VAULT_PASS') {
    [Environment]::SetEnvironmentVariable($n, $null, 'Process')
  }
  $vivos = @($trabajos | Where-Object { $_.State -eq 'Running' })
  if ($vivos) { Write-Host "Aviso: siguen corriendo en otras laptops: $($vivos.Name -join ', ') (Get-Job)" -ForegroundColor Yellow }
}
if ($SoloRemotas) { Write-Host "`nListo: VMs de $($Solo -join ', ') creadas. Sigue con: crear-todo.ps1 -Desde make" -ForegroundColor Green; return }
[IO.File]::AppendAllText($csv, "$(Get-Date -Format s),total,$([math]::Round($total.Elapsed.TotalSeconds)),ok`n", (New-Object Text.UTF8Encoding $false))
Write-Host ("`nListo: infraestructura creada y verificada en {0:hh\:mm\:ss}. Tiempos en {1}" -f $total.Elapsed, $csv) -ForegroundColor Green
