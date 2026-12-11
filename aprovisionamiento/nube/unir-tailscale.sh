#!/usr/bin/env bash
# Une las VMs de nube a la tailnet lanzando `tailscale up` dentro de cada VM con `az vm run-command`
# (no hace falta abrir SSH a internet).
#
#   Con TS_AUTHKEY (reutilizable, tag:raiz, caducidad corta): entra sola, sin enlaces que aprobar,
#   y además trae por la API de Azure (canal autenticado) la llave pública SSH de la VM y la escribe
#   en ~/.ssh/known_hosts. Así no hay que comparar huellas a mano (#72).
#   Sin TS_AUTHKEY: imprime un enlace de login por VM para aprobarlo en el navegador (como antes).
#
# Uso (desde aprovisionamiento/nube, después de terraform apply):
#   TS_AUTHKEY=... ./unir-tailscale.sh            # todas las VMs del output "vms"
#   ./unir-tailscale.sh nube-db01                 # solo una, con enlace
#
# La llave viaja en el script de run-command: el script se borra a sí mismo dentro de la VM al
# terminar y nunca se imprime. Riesgo residual: Azure guarda la configuración de la extensión
# RunCommand (cifrada) hasta la siguiente ejecución; por eso la llave debe caducar pronto.
set -euo pipefail
cd "$(dirname "$0")"

GRUPO="$(terraform output -raw grupo_recursos)"
VMS_JSON="$(terraform output -json vms)"
if [[ $# -gt 0 ]]; then
  HOSTS=("$@")
else
  mapfile -t HOSTS < <(python3 -c 'import json,sys; print("\n".join(json.load(sys.stdin)))' <<<"$VMS_JSON")
fi
CON_LLAVE=0
if [[ -n "${TS_AUTHKEY:-}" ]]; then
  [[ "$TS_AUTHKEY" == tskey-* ]] || { echo "TS_AUTHKEY debe empezar con tskey-"; exit 1; }
  CON_LLAVE=1
fi

tmp="$(umask 077; mktemp)"
trap 'rm -f "$tmp"' EXIT
fallas=0
for h in "${HOSTS[@]}"; do
  recurso="$(python3 -c "import json,sys; print(json.load(sys.stdin)['$h']['recurso'])" <<<"$VMS_JSON")"
  echo "==> $h ($recurso)"
  if [[ $CON_LLAVE == 1 ]]; then
    # Script remoto en un archivo 0600 (az --scripts @archivo): la llave no queda en la línea de comandos.
    cat >"$tmp" <<EOF
cloud-init status --wait >/dev/null 2>&1 || true
command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh >/dev/null 2>&1
if ! tailscale status >/dev/null 2>&1; then
  # La llave va por archivo 0600 (--auth-key=file:) y no en los argumentos: no aparece en ps.
  k=\$(mktemp); printf '%s' '$TS_AUTHKEY' >"\$k"
  tailscale up --auth-key=file:"\$k" --hostname=$h --advertise-tags=tag:raiz >/dev/null 2>&1 || echo "RAIZ_ERROR=tailscale up falló"
  shred -u "\$k"
fi
echo "RAIZ_NOMBRE=\$(tailscale status --json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].split(".")[0])' 2>/dev/null)"
echo "RAIZ_IP=\$(tailscale ip -4 2>/dev/null)"
echo "RAIZ_LLAVE=\$(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)"
# Borra la copia de este script (con la llave) que deja el agente de Azure en la VM
grep -l 'RAIZ_LLAVE=' /var/lib/waagent/run-command/download/*/script.sh 2>/dev/null | xargs -r shred -u
EOF
    salida="$(az vm run-command invoke -g "$GRUPO" -n "$recurso" --command-id RunShellScript \
      --query 'value[0].message' -o tsv --scripts @"$tmp")"
    : >"$tmp"
    nombre="$(grep -oP '^RAIZ_NOMBRE=\K.*' <<<"$salida" || true)"
    ip="$(grep -oP '^RAIZ_IP=\K.*' <<<"$salida" || true)"
    llave="$(grep -oP '^RAIZ_LLAVE=\K.*' <<<"$salida" || true)"
    if grep -q '^RAIZ_ERROR=' <<<"$salida" || [[ -z "$ip" ]]; then
      echo "    ERROR: $h no entró a la tailnet"; fallas=$((fallas + 1)); continue
    fi
    if [[ "$nombre" != "$h" ]]; then
      echo "    ERROR: $h entró como '$nombre' (¿quedó la máquina vieja en la consola de Tailscale?)"
      fallas=$((fallas + 1)); continue
    fi
    echo "    en la tailnet: $ip"
    if [[ "$llave" == ssh-ed25519\ * ]]; then
      ssh-keygen -R "$h" >/dev/null 2>&1 || true
      echo "$h $llave" >>~/.ssh/known_hosts
      echo "    known_hosts: $(ssh-keygen -lf <(echo "$h $llave") | cut -d' ' -f2) (leída por la API de Azure)"
    else
      echo "    AVISO: no pude leer la llave SSH de $h; compárala a mano (runbook, paso 3)"
    fi
  else
    az vm run-command invoke -g "$GRUPO" -n "$recurso" --command-id RunShellScript \
      --query 'value[0].message' -o tsv --scripts "
        cloud-init status --wait >/dev/null 2>&1 || true
        command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
        if tailscale status >/dev/null 2>&1; then echo \"Ya en la tailnet: \$(tailscale ip -4)\"; exit 0; fi
        setsid nohup tailscale up --hostname=$h --advertise-tags=tag:raiz >/root/ts-up.log 2>&1 < /dev/null &
        sleep 10
        grep -o 'https://login.tailscale.com[^ ]*' /root/ts-up.log || cat /root/ts-up.log
      " | grep -E 'login.tailscale.com|Ya en la tailnet|rror' || true
  fi
done
if [[ $CON_LLAVE == 0 ]]; then
  echo
  echo "Aprueba cada enlace en el navegador y verifica con: tailscale status | grep nube-"
fi
exit $(( fallas > 0 ))
