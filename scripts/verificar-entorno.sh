#!/usr/bin/env bash
# Verifica las herramientas del nodo de control (hq-xal-ctl01) o de la máquina de un operador.
set -uo pipefail
falta=0
for cmd in git make python3 ansible ansible-playbook ansible-galaxy ansible-lint tailscale gh claude terraform gitleaks; do
  if command -v "$cmd" >/dev/null; then
    printf "  OK     %s\n" "$cmd"
  else
    printf "  FALTA  %s\n" "$cmd"; falta=1
  fi
done
[[ -f .vault_pass ]] && echo "  OK     .vault_pass presente" || echo "  AVISO  sin .vault_pass (se pedirá la contraseña del vault)"
if command -v tailscale >/dev/null; then
  echo; echo "Dispositivos con tag:raiz visibles:"
  tailscale status | grep -E 'hq-xal|ben-co|nube-' || echo "  (ninguno todavía)"
fi
exit $falta
