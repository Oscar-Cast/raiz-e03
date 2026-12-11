#!/usr/bin/env bash
# make nube-encender | nube-apagar | nube-estado (#85): energía de las VMs de nube desde hq-xal-ctl01.
#   encender  az vm start, primero db01 y luego app01 (el portal necesita la base); al final espera
#             a que abran el 22 por su nombre en la tailnet (MagicDNS).
#   apagar    az vm deallocate (deja de cobrar cómputo), en orden inverso: app01 y luego db01.
#   estado    estado de energía de cada VM.
# Idempotente: encender lo encendido o apagar lo apagado no hace nada.
# Usa la sesión de `az login` del nodo de control; no hay secretos aquí.
set -euo pipefail
cd "$(dirname "$0")/.."
ACCION="${1:-estado}"
EQUIPO="${EQUIPO:-e03}"

az account show >/dev/null 2>&1 || { echo "Falta az login en este usuario"; exit 1; }

GRUPO="$(cd aprovisionamiento/nube && terraform output -raw grupo_recursos 2>/dev/null || echo "raiz-$EQUIPO-nube-rg")"
# "host recurso" por línea, db antes que app; si no hay estado de Terraform, los nombres de la ficha.
VMS="$(cd aprovisionamiento/nube && terraform output -json vms 2>/dev/null | python3 -c '
import json, sys
d = json.load(sys.stdin)
for h in sorted(d, key=lambda h: ("db" not in h, h)):
    print(h, d[h]["recurso"])' 2>/dev/null)" || true
[[ -n "$VMS" ]] || VMS="nube-db01 raiz-$EQUIPO-nube-db01
nube-app01 raiz-$EQUIPO-nube-app01"

# Estado de energía. "no existe" SOLO si Azure dice que no existe; cualquier otro error de az (red,
# sesión vencida, throttling) corta la corrida: nunca se confunde con "apagada" (revisión del #86).
estado() {
  local s
  if s="$(az vm get-instance-view -g "$GRUPO" -n "$1" \
        --query "instanceView.statuses[?starts_with(code,'PowerState/')].displayStatus | [0]" -o tsv 2>&1 </dev/null)"; then
    echo "${s:-desconocido}"
  elif grep -q 'ResourceNotFound\|ResourceGroupNotFound' <<<"$s"; then
    echo "no existe"
  else
    echo "Error al consultar $1 en Azure: $s" >&2; return 1
  fi
}

case "$ACCION" in
  estado)
    while read -r h r; do e="$(estado "$r")"; printf '  %-12s %s\n' "$h" "$e"; done <<<"$VMS" ;;
  encender)
    while read -r h r; do
      e="$(estado "$r")"
      if [[ "$e" == "VM running" ]]; then echo "  $h ya estaba encendida"
      else echo "  $h: $e → encendiendo"; az vm start -g "$GRUPO" -n "$r" -o none </dev/null; echo "  $h encendida"; fi
    done <<<"$VMS"
    echo "Esperando SSH (hasta 5 min)…"
    sin_ssh=0
    while read -r h _; do
      for _ in $(seq 1 30); do
        if timeout 5 bash -c ">/dev/tcp/$h/22" 2>/dev/null; then echo "  $h responde (22/tcp)"; continue 2; fi
        sleep 10
      done
      echo "  ERROR: $h está encendida pero no responde por SSH en 5 min (¿Tailscale tardando?)"
      sin_ssh=$((sin_ssh + 1))
    done <<<"$VMS"
    [[ $sin_ssh == 0 ]] || exit 1 ;;
  apagar)
    while read -r h r; do
      e="$(estado "$r")"
      if [[ "$e" == "VM deallocated" || "$e" == "no existe" ]]; then echo "  $h ya estaba apagada ($e)"
      else echo "  $h: $e → apagando (deallocate)"; az vm deallocate -g "$GRUPO" -n "$r" -o none </dev/null; echo "  $h apagada"; fi
    done < <(tac <<<"$VMS") ;;
  *) echo "Uso: $0 encender|apagar|estado"; exit 2 ;;
esac
