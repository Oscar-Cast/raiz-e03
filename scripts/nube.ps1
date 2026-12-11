# Botón de la nube (#85): enciende, apaga o consulta nube-app01 y nube-db01 desde la laptop del
# orquestador. Llama por SSH a hq-xal-ctl01, donde vive la sesión de `az login`, y ejecuta
# make nube-encender | nube-apagar | nube-estado.
#
#   powershell -ExecutionPolicy Bypass -File scripts\nube.ps1 -Accion encender
#
# Sin -Accion muestra el estado y pregunta qué hacer (es lo que abre el doble clic en nube.cmd).
# ctl01 debe estar encendida. Por omisión se entra por el reenvío de puertos de VirtualBox
# (127.0.0.1:2222); cámbialo con -Destino y -Puerto (p. ej. -Destino cosa@hq-xal-ctl01 -Puerto 22).
param(
    [ValidateSet('encender', 'apagar', 'estado')]
    [string]$Accion = '',
    [string]$Destino = 'cosa@127.0.0.1',
    [int]$Puerto = 2222,
    [string]$Repo = '~/raiz-e03'
)
$ErrorActionPreference = 'Stop'

function Invocar([string]$a) {
    Write-Host "== nube: $a ==" -ForegroundColor Cyan
    & ssh -o ConnectTimeout=10 -p $Puerto $Destino "cd $Repo && make nube-$a"
    if ($LASTEXITCODE -ne 0) { throw "make nube-$a terminó con código $LASTEXITCODE (¿ctl01 encendida?)" }
}

if (-not $Accion) {
    Invocar 'estado'
    $r = Read-Host "`n[E]ncender, [A]pagar o Enter para salir"
    switch ($r.ToLower()) {
        'e' { $Accion = 'encender' }
        'a' { $Accion = 'apagar' }
        default { exit 0 }
    }
}
Invocar $Accion
# Después de encender o apagar, el estado que reporta Azure, para confirmar cómo quedó.
if ($Accion -ne 'estado') { Invocar 'estado' }
