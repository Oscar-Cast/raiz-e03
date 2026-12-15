#!/bin/bash
# Primer arranque de hq-xal-hv01 (lo ejecuta proxmox-first-boot.service una sola vez).
# Repos sin suscripción + VMware Tools; luego instala raiz-primer-arranque, igual que en Debian.
# construir-isos.sh agrega al final la carga de aprovisionamiento/vmware/guest/ (tar.gz en base64).
exec >>/root/primer-arranque.log 2>&1
set -x
for f in /etc/apt/sources.list.d/pve-enterprise.sources /etc/apt/sources.list.d/ceph.sources; do
  [ -f "$f" ] && { grep -q '^Enabled:' "$f" && sed -i 's/^Enabled:.*/Enabled: no/' "$f" || echo 'Enabled: no' >> "$f"; }
done
cat > /etc/apt/sources.list.d/pve-no-subscription.sources <<'EOT'
Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: trixie
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOT
for i in 1 2 3 4 5; do apt-get update && break; sleep 10; done
DEBIAN_FRONTEND=noninteractive apt-get install -y open-vm-tools curl sudo python3
systemctl enable --now open-vm-tools

carga=$(mktemp -d)
sed -n '/^__CARGA_RAIZ__$/,$p' "$0" | tail -n +2 | base64 -d | tar xz -C "$carga"
sh "$carga/instalar.sh"
systemctl start --no-block raiz-primer-arranque.service
exit 0
__CARGA_RAIZ__
