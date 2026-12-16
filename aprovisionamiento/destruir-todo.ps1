<#
.SYNOPSIS
  Punto de entrada único para DESTRUIR toda la infraestructura (#72; U8 y condición de aprobación 3).
  Corre en la laptop del orquestador. Pide confirmación una sola vez, al principio.

.DESCRIPTION
  Fases (se detiene en la primera falla; lo ya borrado no se repite al volver a correrlo):
    1. respaldo  copia de ctl01 a esta laptop la llave del nodo de control
                 (%USERPROFILE%\.ssh\raiz-ctl01_ed25519, la usa crear-todo.ps1) y ~/raiz-crear.
    2. nube      en ctl01: make destruir CONFIRMAR=si (Terraform destroy, comprueba que el grupo de
                 recursos ya no existe y quita nube-app01/nube-db01 de la tailnet).
    3. evidencia copia otra vez ~/raiz-crear (con el registro de la destrucción) a
                 %USERPROFILE%\raiz-evidencia\<fecha>\: es la evidencia de la condición 3.
    4. tailnet   en ctl01: scripts/tailscale-borrar.sh con las 10 VMs locales, para que al crearlas
                 otra vez entren con su nombre y no como <host>-1.
    5. remotas   en paralelo, por SSH: destruir-vm.ps1 de cada VM en la laptop de Abdel y en la de Fátima.
    6. locales   virtualbox/destruir-vm.ps1: mon01, ldap01, idp01 y al final hq-xal-ctl01.
  No toca lo que no es una VM del proyecto: ISOs, imágenes base Windows (raiz-base-*), repositorios.

  TS_API_KEY (tskey-api-..., caducidad corta) se pide al empezar si no está en el entorno; viaja a
  ctl01 por la entrada estándar de ssh.

.PARAMETER Desde
  Retoma desde una fase (respaldo|nube|evidencia|tailnet|remotas|locales).
.PARAMETER Solo
  En la fase remotas, solo esas laptops (abdel, fatima).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\destruir-todo.ps1
#>
[CmdletBinding()]
param(
  [ValidateSet('respaldo', 'nube', 'evidencia', 'tailnet', 'remotas', 'locales')][string]$Desde = 'respaldo',
  [ValidateSet('abdel', 'fatima')][string[]]$Solo = @('abdel', 'fatima'),
  [string]$LlaveCtl = (Join-Path $env:USERPROFILE '.ssh\raiz-ctl01_ed25519'),
  [string]$Usuario = 'cosa',
  [string]$Equipo = 'e03'
)
$ErrorActionPreference = 'Stop'
$laptops = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'laptops.psd1')
$sello = Get-Date -Format 'yyyyMMdd-HHmmss'
$evidencia = Join-Path $env:USERPROFILE "raiz-evidencia\$sello"
$puertoCtl = 2222
$sshCtl = @('-o', 'BatchMode=yes', '-o', 'ServerAliveInterval=30', '-p', "$puertoCtl", "$Usuario@127.0.0.1")
$ctl = 'hq-xal-ctl01'
$locales = @($laptops.orquestador.Vms | Where-Object { $_ -ne $ctl })
$todasLocales = @($laptops.Values | ForEach-Object { $_.Vms })   # las 10 VMs de las laptops
$total = [Diagnostics.Stopwatch]::StartNew()
$activa = $false

function Invoke-Nativo([scriptblock]$b) { $ErrorActionPreference = 'Continue'; & $b }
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
function Test-Ctl { Invoke-Nativo { & ssh @sshCtl -o ConnectTimeout=10 true 2>$null } | Out-Null; $LASTEXITCODE -eq 0 }
function Copy-Evidencia {
  New-Item -ItemType Directory -Force $evidencia | Out-Null
  Invoke-Nativo { & scp -q -r -o BatchMode=yes -P $puertoCtl "$Usuario@127.0.0.1:raiz-crear" $evidencia }
  if ($LASTEXITCODE -ne 0) { throw "No pude copiar ~/raiz-crear de ctl01 a $evidencia" }
  Write-Host "  evidencia en $evidencia\raiz-crear"
}
function Set-Fase([string]$fase, [scriptblock]$bloque) {
  if ($fase -eq $Desde) { $script:activa = $true }
  if (-not $script:activa) { Write-Host "(salto la fase $fase)"; return }
  Write-Host ("`n=== {0:HH:mm:ss} fase {1}" -f (Get-Date), $fase) -ForegroundColor Cyan
  try { & $bloque } catch {
    Write-Host "Falló la fase '$fase': $($_.Exception.Message)`nCorrige y retoma con: destruir-todo.ps1 -Desde $fase" -ForegroundColor Red
    throw
  }
}

# --- Antes de confirmar: sesión de Azure en ctl01 con token de ARM y de Graph ---
# Sin el de Graph, make destruir falla en Terraform (AADSTS50076) y la destrucción queda a medias.
if (-not (Test-Ctl)) { throw "No entro a ctl01 (127.0.0.1:$puertoCtl): sin él no se puede destruir la nube con código. No se borró nada." }
$tokens = 'az account get-access-token -o none && az account get-access-token --resource-type ms-graph -o none'
Invoke-Nativo { & ssh @sshCtl $tokens 2>$null } | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Host 'Falta la sesión de Azure (ARM o Graph) en ctl01. Abre el enlace, escribe el código y elige la cuenta del equipo.' -ForegroundColor Yellow
  & ssh -t -p $puertoCtl "$Usuario@127.0.0.1" 'az login --use-device-code --scope https://graph.microsoft.com//.default -o none'
  Invoke-Nativo { & ssh @sshCtl $tokens 2>$null } | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Sigue sin haber token de ARM o de Graph en ctl01. No se borró nada.' }
}

# --- Confirmación de la persona (CLAUDE.md, regla 7) ---
Write-Host @"
Esto BORRA, sin vuelta atrás:
  - la nube del equipo $Equipo (Terraform destroy del grupo de recursos), y
  - las VMs de las tres laptops, también las de otras personas:
      esta laptop        : $($laptops.orquestador.Vms -join ', ')
      $($laptops.abdel.Ssh) (Abdel)   : $($laptops.abdel.Vms -join ', ')
      $($laptops.fatima.Ssh) (Fátima): $($laptops.fatima.Vms -join ', ')
Los datos que solo viven en esas VMs se pierden (contraseñas de personas, OTP, correo, base del portal
salvo sus respaldos en Blob). No se tocan ISOs, imágenes base ni repositorios.
"@ -ForegroundColor Yellow
if ((Read-Host "Para continuar escribe exactamente: DESTRUIR $Equipo") -cne "DESTRUIR $Equipo") { Write-Host 'Cancelado: no se borró nada.'; exit 1 }

$api = $env:TS_API_KEY
if (-not $api -and [array]::IndexOf(@('respaldo', 'nube', 'evidencia', 'tailnet'), $Desde) -ge 0) {
  $s = Read-Host -AsSecureString 'TS_API_KEY (tskey-api-..., para quitar las VMs de la tailnet; Enter para hacerlo a mano en la consola)'
  $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try { $api = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}
if ($api -and $api -notlike 'tskey-api-*') { throw 'TS_API_KEY debe empezar con tskey-api-' }

try {
  Set-Fase 'respaldo' {
    if (-not (Test-Ctl)) { throw "No entro a ctl01 (127.0.0.1:$puertoCtl): sin él no se puede destruir la nube con código" }
    New-Item -ItemType Directory -Force (Split-Path $LlaveCtl) | Out-Null
    Invoke-Nativo { & scp -q -o BatchMode=yes -P $puertoCtl "$Usuario@127.0.0.1:.ssh/id_ed25519" $LlaveCtl }
    if ($LASTEXITCODE -ne 0) { throw 'No pude respaldar la llave del nodo de control' }
    Invoke-Nativo { & scp -q -o BatchMode=yes -P $puertoCtl "$Usuario@127.0.0.1:.ssh/id_ed25519.pub" "$LlaveCtl.pub" }
    # Solo esta cuenta de Windows puede leer la llave
    Invoke-Nativo { & icacls $LlaveCtl /inheritance:r /grant:r "*$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value):F" } | Out-Null
    Write-Host "  llave del nodo de control en $LlaveCtl"
    Copy-Evidencia
  }

  Set-Fase 'nube' {
    $codigo = Invoke-SshEntrada ($sshCtl + "IFS= read -r TS_API_KEY; export TS_API_KEY; cd ~/raiz-e03 && export PATH=`$HOME/.local/bin:`$PATH && make destruir CONFIRMAR=si EQUIPO=$Equipo") ("$api`n")
    if ($codigo -ne 0) { throw "make destruir terminó con código ${codigo}: la nube puede seguir viva (no sigo, para no perder ctl01 y su estado de Terraform)" }
  }

  Set-Fase 'evidencia' { Copy-Evidencia }

  Set-Fase 'tailnet' {
    if (-not $api) {
      Write-Host "  Sin TS_API_KEY: borra a mano en la consola de Tailscale: $($todasLocales -join ', ')" -ForegroundColor Yellow
      return
    }
    $codigo = Invoke-SshEntrada ($sshCtl + "IFS= read -r TS_API_KEY; export TS_API_KEY; cd ~/raiz-e03 && scripts/tailscale-borrar.sh $($todasLocales -join ' ')") ("$api`n")
    if ($codigo -ne 0) { throw "tailscale-borrar.sh terminó con código $codigo" }
  }

  Set-Fase 'remotas' {
    $trabajos = foreach ($l in $Solo) {
      $c = $laptops[$l]
      Start-Job -Name $l -ArgumentList $c -ScriptBlock {
        param($c)
        foreach ($vm in $c.Vms) {
          # -EncodedCommand: igual en cmd (loki) que en PowerShell (honeyclown) como shell de SSH
          $codigo = "& '$($c.Repo)\aprovisionamiento\$($c.Destruir)\destruir-vm.ps1' -Nombre $vm -Confirm:`$false; exit [int](-not `$?)"
          if ($c.Destruir -eq 'vmware') {
            # vmware\destruir-vm.ps1 falla si la VM no está en su carpeta: ya borrada (retomar) o
            # hecha a mano fuera de ella (la hv01 original, que se aparta a mano). Entonces no hay nada que borrar.
            $codigo = "if (-not (Test-Path (Join-Path `$env:USERPROFILE 'Documents\Virtual Machines\raiz\$vm\$vm.vmx'))) { 'No existe $vm en la carpeta raiz: nada que borrar.'; exit 0 }; " + $codigo
          }
          $codigo = "`$ProgressPreference = 'SilentlyContinue'; " + $codigo   # sin ruido CLIXML por stderr
          $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($codigo))
          $ErrorActionPreference = 'Continue'
          & ssh -o BatchMode=yes -o ServerAliveInterval=30 $c.Ssh "powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand $b64" 2>&1 |
            Where-Object { "$_" -notmatch 'post-quantum|store now|upgraded|openssh.com/pq' } | ForEach-Object { "  [$vm] $_" }
          if ($LASTEXITCODE -ne 0) { throw "$vm no se borró (código $LASTEXITCODE)" }
        }
      }
    }
    $trabajos | Wait-Job | Out-Null
    $fallas = @()
    foreach ($t in $trabajos) {
      Receive-Job $t -ErrorAction SilentlyContinue -ErrorVariable errores | ForEach-Object { Write-Host "  $($t.Name): $_" }
      if ($t.State -ne 'Completed' -or $errores) { $fallas += $t.Name; Write-Host "  $($t.Name): FALLÓ: $($errores -join ' ')" -ForegroundColor Red }
    }
    if ($fallas) { throw "Falló en: $($fallas -join ', '). Retoma con -Desde remotas -Solo $($fallas -join ',')" }
  }

  Set-Fase 'locales' {
    foreach ($v in ($locales + $ctl)) {
      & (Join-Path $PSScriptRoot 'virtualbox\destruir-vm.ps1') -Nombre $v -Confirm:$false
    }
    Invoke-Nativo { & ssh-keygen -R "[127.0.0.1]:$puertoCtl" 2>$null } | Out-Null
  }
} finally {
  $api = $null
}
Write-Host ("`nListo: todo destruido en {0:hh\:mm\:ss}. Evidencia en {1}" -f $total.Elapsed, $evidencia) -ForegroundColor Green
