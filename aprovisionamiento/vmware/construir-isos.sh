#!/usr/bin/env bash
# Construye las dos ISOs de instalación desatendida que usa crear-vm.ps1 (VMs de Abdel, VMware):
#   debian-13-raiz-vmware.iso   Debian 13 DVD + preseed.cfg + menú GRUB automático + guest/
#   proxmox-raiz-vmware.iso     Proxmox VE + answer.toml + primer-arranque.sh (con guest/ dentro)
#
# Uso (en WSL o cualquier Debian):
#   bash aprovisionamiento/vmware/construir-isos.sh <debian-13.x-amd64-DVD-1.iso> <proxmox-ve_9.x.iso> <carpeta-salida>
# Contraseña de root de las VMs: la pide sin eco (o la lee de la entrada estándar, una línea) y solo
# su hash SHA-512 entra en las ISOs. Las ISOs llevan ese hash: NO se comparten ni se suben a ningún lado.
# Requiere: xorriso, proxmox-auto-install-assistant, openssl.
#   apt install xorriso   ·   proxmox-auto-install-assistant: repo pve-no-subscription de Proxmox
set -euo pipefail

aqui=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$aqui/../.." && pwd)
if [[ $# -ne 3 ]]; then sed -n '2,11p' "$0"; exit 1; fi
dvd=$1; pve=$2; salida=$3

for t in xorriso proxmox-auto-install-assistant openssl tar base64; do
  command -v "$t" >/dev/null || { echo "Falta $t"; exit 1; }
done
[[ -f "$dvd" ]] || { echo "No existe $dvd"; exit 1; }
[[ -f "$pve" ]] || { echo "No existe $pve"; exit 1; }
mkdir -p "$salida"

# Sin variables de entorno ni argumentos: así la contraseña no queda en el historial ni en ps
if [[ -t 0 ]]; then
  read -rsp "Contraseña de root para las VMs: " clave; echo
  read -rsp "Repítela: " clave2; echo
  [[ "$clave" == "$clave2" ]] || { echo "No coinciden"; exit 1; }
  unset clave2
else
  IFS= read -r clave || true
fi
[[ -n "${clave:-}" ]] || { echo "Contraseña vacía"; exit 1; }
hash=$(printf '%s\n' "$clave" | openssl passwd -6 -stdin)
unset clave
[[ "$hash" =~ ^\$6\$[./A-Za-z0-9]+\$[./A-Za-z0-9]+$ ]] || { echo "No se pudo calcular el hash SHA-512"; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Lo que se copia dentro de cada VM: el primer arranque y preparar-vm-debian.sh del repo
mkdir "$tmp/raiz"
cp "$aqui"/guest/* "$tmp/raiz/"
cp "$repo/scripts/preparar-vm-debian.sh" "$tmp/raiz/"

echo "==> Debian: $salida/debian-13-raiz-vmware.iso"
sed "s|__HASH_ROOT__|$hash|" "$aqui/debian/preseed.cfg" > "$tmp/preseed.cfg"
rm -f "$salida/debian-13-raiz-vmware.iso"
xorriso -report_about WARNING -indev "$dvd" -outdev "$salida/debian-13-raiz-vmware.iso" \
  -map "$tmp/preseed.cfg" /preseed.cfg \
  -map "$aqui/debian/grub.cfg" /boot/grub/grub.cfg \
  -map "$tmp/raiz" /raiz \
  -boot_image any replay

echo "==> Proxmox: $salida/proxmox-raiz-vmware.iso"
sed "s|__HASH_ROOT__|$hash|" "$aqui/proxmox/answer.toml" > "$tmp/answer.toml"
proxmox-auto-install-assistant validate-answer "$tmp/answer.toml"
{ cat "$aqui/proxmox/primer-arranque.sh"; tar cz -C "$tmp/raiz" . | base64; } > "$tmp/primer-arranque.sh"
chmod +x "$tmp/primer-arranque.sh"
rm -f "$salida/proxmox-raiz-vmware.iso"
proxmox-auto-install-assistant prepare-iso "$pve" --fetch-from iso --answer-file "$tmp/answer.toml" \
  --on-first-boot "$tmp/primer-arranque.sh" --tmp "$tmp" --output "$salida/proxmox-raiz-vmware.iso"

ls -lh "$salida"/debian-13-raiz-vmware.iso "$salida"/proxmox-raiz-vmware.iso
