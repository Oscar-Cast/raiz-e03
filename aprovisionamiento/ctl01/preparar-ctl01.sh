#!/usr/bin/env bash
# Completa hq-xal-ctl01 recién creado para que sea el nodo de control (#72). Lo llama
# aprovisionamiento/crear-todo.ps1 por SSH (usuario de la VM, no root), después de crear-vm.ps1.
#
#   Entrada estándar, una línea cada uno (no viajan en la línea de comandos ni quedan en el historial):
#     1. contraseña del usuario de la VM (para sudo)
#     2. contraseña del vault (se guarda en ~/raiz-e03/.vault_pass, modo 600)
#   Antes, crear-todo.ps1 copia a ~/.ssh/id_ed25519 la llave del nodo de control (la misma que tenía
#   el ctl01 anterior: está en GitHub de Oscar-Cast, así que las VMs nuevas la aceptan y git clona).
#
# Instala lo mismo que verificar-entorno.sh revisa, con las versiones del ctl01 que se usó en el
# proyecto: git, make, pipx (ansible 15.0.0 = core 2.22, ansible-lint 26.11.1), terraform (repo de
# HashiCorp), azure-cli y gitleaks (Debian). Idempotente: repetirlo no cambia nada.
# El inicio de sesión de Azure (az login) lo pide crear-todo.ps1 aparte: es interactivo.
set -euo pipefail
RAMA="${RAMA:-main}"
REPO="${REPO:-git@github.com:Oscar-Cast/raiz-e03.git}"
DESTINO="$HOME/raiz-e03"
IFS= read -r SUDO_PASS
IFS= read -r VAULT_PASS
s() { printf '%s\n' "$SUDO_PASS" | sudo -S -p '' "$@"; }
paso() { echo "=== $(date +%T) $*"; }

paso "paquetes de Debian"
s env DEBIAN_FRONTEND=noninteractive apt-get update -qq
s env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git make python3 pipx curl gpg ca-certificates \
  azure-cli gitleaks >/dev/null

paso "terraform (repositorio de HashiCorp)"
if ! command -v terraform >/dev/null; then
  tmp="$(mktemp)"
  curl -fsSL https://apt.releases.hashicorp.com/gpg | gpg --dearmor --yes -o "$tmp"
  s install -m 0644 "$tmp" /usr/share/keyrings/hashicorp-archive-keyring.gpg; rm -f "$tmp"
  # Sin tubería hacia sudo: s() ya usa la entrada estándar para la contraseña
  tmp="$(mktemp)"
  echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(. /etc/os-release; echo "$VERSION_CODENAME") main" >"$tmp"
  s install -m 0644 "$tmp" /etc/apt/sources.list.d/hashicorp.list; rm -f "$tmp"
  s env DEBIAN_FRONTEND=noninteractive apt-get update -qq
  s env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq terraform >/dev/null
fi

paso "ansible y ansible-lint (pipx)"
export PATH="$HOME/.local/bin:$PATH"
# --include-deps: ansible-playbook, ansible-galaxy, ansible-vault... vienen de ansible-core (dependencia)
if ! pipx list --short 2>/dev/null | grep -q '^ansible 15.0.0' || ! command -v ansible-galaxy >/dev/null; then
  pipx install --force --include-deps 'ansible==15.0.0'
fi
pipx list --short 2>/dev/null | grep -q '^ansible-lint 26.11.1' || pipx install --force 'ansible-lint==26.11.1'
grep -qs 'local/bin' "$HOME/.profile" || echo 'export PATH="$HOME/.local/bin:$PATH"' >>"$HOME/.profile"

paso "llave SSH y huella de GitHub"
[[ -f "$HOME/.ssh/id_ed25519" ]] || { echo "Falta ~/.ssh/id_ed25519 (crear-todo.ps1 la copia antes)"; exit 1; }
chmod 700 "$HOME/.ssh"; chmod 600 "$HOME/.ssh/id_ed25519"
# Huella publicada por GitHub (docs.github.com, "GitHub's SSH key fingerprints"): sin aceptar a ciegas
GITHUB_KEY='github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl'
grep -qsF "$GITHUB_KEY" "$HOME/.ssh/known_hosts" || echo "$GITHUB_KEY" >>"$HOME/.ssh/known_hosts"

paso "repositorio ($RAMA)"
if [[ ! -d "$DESTINO/.git" ]]; then
  git clone --branch "$RAMA" "$REPO" "$DESTINO"
else
  git -C "$DESTINO" fetch -q origin && git -C "$DESTINO" checkout -q "$RAMA" && git -C "$DESTINO" pull -q --ff-only
fi

paso ".vault_pass"
( umask 077; printf '%s\n' "$VAULT_PASS" >"$DESTINO/.vault_pass" )
unset VAULT_PASS

paso "colecciones de Ansible"
make -C "$DESTINO" deps >/dev/null

# MTU de tailscale0 (#123): el rol comun la fija al aplicar, pero make crear necesita llegar antes a
# la nube; con 1280 los paquetes grandes se pierden y el SSH a nube-db01 se cuelga.
if ip link show tailscale0 >/dev/null 2>&1; then s ip link set dev tailscale0 mtu 1200; fi
unset SUDO_PASS

paso "verificación"
cd "$DESTINO" && bash scripts/verificar-entorno.sh || true
echo "Listo: hq-xal-ctl01 preparado como nodo de control (falta az login, lo pide crear-todo.ps1)."
