#!/usr/bin/env bash
# Une las VMs de nube a la tailnet SIN authkey: lanza `tailscale up` dentro de cada VM con
# `az vm run-command` (no hace falta abrir SSH a internet) e imprime el enlace de login para
# que una persona lo apruebe en el navegador.
#
# Uso (desde aprovisionamiento/nube, después de `make nube-aplicar`):
#   ./unir-tailscale.sh            # todas las VMs del output "vms"
#   ./unir-tailscale.sh nube-db01  # solo una
set -euo pipefail
cd "$(dirname "$0")"

GRUPO="$(terraform output -raw grupo_recursos)"
if [[ $# -gt 0 ]]; then
  HOSTS=("$@")
else
  mapfile -t HOSTS < <(terraform output -json vms | python3 -c 'import json,sys; print("\n".join(json.load(sys.stdin)))')
fi

for h in "${HOSTS[@]}"; do
  recurso="$(terraform output -json vms | python3 -c "import json,sys; print(json.load(sys.stdin)['$h']['recurso'])")"
  echo "==> $h ($recurso)"
  az vm run-command invoke -g "$GRUPO" -n "$recurso" --command-id RunShellScript \
    --query 'value[0].message' -o tsv --scripts "
      cloud-init status --wait >/dev/null 2>&1 || true
      command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
      if tailscale status >/dev/null 2>&1; then echo \"Ya en la tailnet: \$(tailscale ip -4)\"; exit 0; fi
      setsid nohup tailscale up --hostname=$h --advertise-tags=tag:raiz >/root/ts-up.log 2>&1 < /dev/null &
      sleep 10
      grep -o 'https://login.tailscale.com[^ ]*' /root/ts-up.log || cat /root/ts-up.log
    " | grep -E 'login.tailscale.com|Ya en la tailnet|rror' || true
done
echo
echo "Aprueba cada enlace en el navegador y verifica con: tailscale status | grep nube-"
