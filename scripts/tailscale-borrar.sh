#!/usr/bin/env bash
# Quita máquinas de la tailnet por la API de Tailscale, para que al recrearlas entren con su
# nombre y no como <host>-1 (#72). Solo borra las que tengan EXACTAMENTE uno de los nombres
# dados Y la etiqueta tag:raiz; nunca toca equipos personales ni sin etiqueta.
#
#   read -rs TS_API_KEY; export TS_API_KEY        # tskey-api-... (caducidad corta; nunca en el repo)
#   scripts/tailscale-borrar.sh nube-app01 nube-db01
#   scripts/tailscale-borrar.sh --solo-mostrar nube-app01   # no borra, solo dice qué borraría
set -euo pipefail
SOLO_MOSTRAR=0
[[ "${1:-}" == --solo-mostrar ]] && { SOLO_MOSTRAR=1; shift; }
[[ $# -gt 0 ]] || { echo "Uso: $0 [--solo-mostrar] <host> [host...]"; exit 1; }
[[ "${TS_API_KEY:-}" == tskey-api-* ]] || { echo "Falta TS_API_KEY (tskey-api-...)"; exit 1; }

api() {  # api <método> <ruta>: la llave va por stdin (-K -), no en la línea de comandos
  printf 'user = "%s:"\n' "$TS_API_KEY" | curl -fsS -K - -X "$1" "https://api.tailscale.com/api/v2$2"
}

dispositivos="$(api GET /tailnet/-/devices)"
FILTRO='
import json, sys
nombres = set(sys.argv[1:])
for d in json.load(sys.stdin)["devices"]:
    if d.get("hostname") in nombres and "tag:raiz" in (d.get("tags") or []):
        print(d["id"], d["hostname"], d["name"], d.get("lastSeen", ""), sep="\t")
'
mapfile -t candidatos < <(python3 -c "$FILTRO" "$@" <<<"$dispositivos")
if [[ ${#candidatos[@]} -eq 0 ]]; then echo "Ninguna máquina con esos nombres y tag:raiz."; exit 0; fi
for c in "${candidatos[@]}"; do
  IFS=$'\t' read -r id host nombre visto <<<"$c"
  if [[ $SOLO_MOSTRAR == 1 ]]; then
    echo "borraría: $host ($nombre, visto $visto)"
  else
    api DELETE "/device/$id" >/dev/null && echo "borrada de la tailnet: $host ($nombre)"
  fi
done
