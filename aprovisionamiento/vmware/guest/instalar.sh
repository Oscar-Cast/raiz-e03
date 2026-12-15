#!/bin/sh
# Copia los scripts de RAIZ al sistema instalado y activa el primer arranque.
# Debian: lo llama el preseed (late_command, dentro de /target). Proxmox: su script de primer arranque.
set -eu
d=$(dirname "$0")
install -m 755 "$d/preparar-vm-debian.sh" /usr/local/sbin/preparar-vm-debian.sh
install -m 755 "$d/raiz-primer-arranque.sh" /usr/local/sbin/raiz-primer-arranque
install -m 644 "$d/raiz-primer-arranque.service" /etc/systemd/system/raiz-primer-arranque.service
systemctl enable raiz-primer-arranque.service
