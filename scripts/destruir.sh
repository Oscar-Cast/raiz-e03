#!/usr/bin/env bash
# make destruir (#72): destruye desde hq-xal-ctl01 lo que se crea desde el nodo de control.
#   1. nube      terraform destroy (pide confirmación de Terraform salvo CONFIRMAR=si)
#   2. tailnet   quita nube-app01 y nube-db01 de la tailnet (scripts/tailscale-borrar.sh) si hay
#                TS_API_KEY; si no, recuerda hacerlo en la consola.
# Las VMs locales se destruyen con el script de cada laptop (#69, #70, #71; orquestado en #72).
# Condición de aprobación 3: la evidencia de la destrucción queda en ~/raiz-crear/.
set -euo pipefail
cd "$(dirname "$0")/.."
EQUIPO="${EQUIPO:-e03}"
REGISTROS="$HOME/raiz-crear"; mkdir -p "$REGISTROS"
log="$REGISTROS/$(date +%Y%m%d-%H%M%S)-destruir.log"

az account show >/dev/null 2>&1 || { echo "Falta az login"; exit 1; }
AUTO=(); [[ "${CONFIRMAR:-}" == si ]] && AUTO=(-input=false -auto-approve)   # sin CONFIRMAR, Terraform pregunta
GRUPO="$(cd aprovisionamiento/nube && terraform output -raw grupo_recursos 2>/dev/null || echo "raiz-$EQUIPO-nube-rg")"
HOSTS_NUBE="$(cd aprovisionamiento/nube && terraform output -json vms 2>/dev/null |
  python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)))' 2>/dev/null || echo "nube-app01 nube-db01")"

echo "=== $(date +%T) nube (registro: $log)"
(cd aprovisionamiento/nube && export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)" &&
  terraform destroy "${AUTO[@]}" -var "equipo=$EQUIPO") 2>&1 | tee "$log"
existe="$(az group exists -n "$GRUPO" 2>/dev/null || echo desconocido)"
echo "Comprobación: ¿existe el grupo $GRUPO? $existe" | tee -a "$log"
[[ "$existe" == false ]] || { echo "ERROR: el grupo $GRUPO sigue existiendo (o no se pudo comprobar)" | tee -a "$log"; exit 1; }

echo "=== tailnet"
if [[ -n "${TS_API_KEY:-}" ]]; then
  # shellcheck disable=SC2086
  scripts/tailscale-borrar.sh $HOSTS_NUBE | tee -a "$log"
else
  echo "Sin TS_API_KEY: borra a mano en la consola de Tailscale: $HOSTS_NUBE" | tee -a "$log"
fi
for h in $HOSTS_NUBE; do ssh-keygen -R "$h" >/dev/null 2>&1 || true; done
echo "Listo. Evidencia en $log"
