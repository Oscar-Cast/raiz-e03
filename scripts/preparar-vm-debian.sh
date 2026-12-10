#!/usr/bin/env bash
# Prepara una VM Debian 13 recién instalada para que el orquestador la administre.
# Se ejecuta DENTRO de la VM, como root. Dos modos:
#
#   MODO LAN (los tres en la misma red; recomendado cuando trabajan juntos):
#     La VM necesita 2 adaptadores: 1) NAT (internet)  2) Puente/Bridged (red del equipo).
#     MODO=lan IP_FICHA=10.10.17.12 bash preparar-vm-debian.sh <nombre-host> <usuarios-github...>
#
#   MODO TAILSCALE (cada quien en su casa):
#     export TS_AUTHKEY='tskey-auth-...'
#     IP_FICHA=10.10.17.12 bash preparar-vm-debian.sh <nombre-host> <usuario-github-orquestador> [otros...]
#
# Ejemplo:
#   IP_FICHA=10.10.17.12 bash preparar-vm-debian.sh ben-coa-nas01 usuario-orquestador usuario-abdel
#
# Qué hace: nombre de host, usuario "ansible" con sudo sin contraseña y las llaves SSH públicas
# de los usuarios de GitHub indicados, la IP de la ficha en el adaptador puente (si se da IP_FICHA)
# y, en modo Tailscale, une la VM a la tailnet con la etiqueta tag:raiz.
#
# IP_FICHA también hace falta en modo Tailscale: los roles la usan en todos los entornos (p. ej. el
# rol ldap verifica binds en ldap://<ip_ficha>). Sin ella, make aplicar falla (#69).
# Se puede ejecutar otra vez sin daño: si la VM ya está en la tailnet, no pide la llave.
# MODO=prueba: ni IP de la ficha ni Tailscale (VMs de prueba con nombre fuera del inventario).
# La usa aprovisionamiento/virtualbox/crear-vm.ps1 para preparar las VMs sin entrar a ellas.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then echo "Ejecuta como root (su -)"; exit 1; fi
# Con "su" sin guion el PATH no trae /usr/sbin (useradd, ifup, ...)
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
if [[ $# -lt 2 ]]; then
  echo "Uso: $0 <nombre-host> <usuario-github> [usuario-github...]"; exit 1
fi
NOMBRE="$1"; shift
if ! [[ "$NOMBRE" =~ ^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-(srv|hv|mon|mail|nas|ldap|dc|idp|app|db|ctl)[0-9]{2}$ ]]; then
  echo "El nombre '$NOMBRE' no sigue la convención <sitio>-<funcion><nn> de la ficha"; exit 1
fi
MODO="${MODO:-tailscale}"
case "$MODO" in lan|tailscale|dev|prueba) ;; *) echo "MODO debe ser lan, tailscale/dev o prueba"; exit 1;; esac
# TS_AUTHKEY_STDIN=1 : la llave llega por la entrada estándar (así no queda en la línea de comandos
# ni en un archivo). Se toma la primera línea que empiece con "tskey-"; las demás (p. ej. la
# contraseña que consume sudo -S) se ignoran.
if [[ "${TS_AUTHKEY_STDIN:-}" == 1 ]]; then
  TS_AUTHKEY=""
  while IFS= read -r linea; do
    linea="${linea%$'\r'}"
    [[ "$linea" == tskey-* ]] && { TS_AUTHKEY="$linea"; break; }
  done
  [[ -n "$TS_AUTHKEY" ]] || unset TS_AUTHKEY
fi
if [[ "$MODO" == prueba ]]; then
  # Modo prueba (nombre fuera del inventario): sin IP de la ficha ni Tailscale, para no chocar
  # con la VM real del equipo (contrato común en #80).
  unset IP_FICHA TS_AUTHKEY
elif [[ "$MODO" == lan ]]; then
  : "${IP_FICHA:?Define IP_FICHA con la IP de la ficha para este host (ver inventario/hosts.yml)}"
else
  [[ -n "${IP_FICHA:-}" ]] || echo "AVISO: sin IP_FICHA la VM no tendrá su IP de la ficha y make aplicar puede fallar (#69)"
  # Ya unida a la tailnet: no hace falta la llave
  if ! tailscale status >/dev/null 2>&1; then
    : "${TS_AUTHKEY:?Define TS_AUTHKEY con la llave de Tailscale, o usa MODO=lan}"
  fi
fi

echo "==> Paquetes base"
apt-get update -qq
apt-get install -y -qq sudo openssh-server python3 curl ca-certificates
# ifupdown solo si no hay ningún ifup: en Proxmox ya está ifupdown2 e instalar ifupdown lo quitaría
dpkg -s ifupdown2 >/dev/null 2>&1 || command -v ifup >/dev/null || apt-get install -y -qq ifupdown

echo "==> Nombre de host: $NOMBRE"
hostnamectl set-hostname "$NOMBRE"
sed -i "/^127\.0\.1\.1/d" /etc/hosts
echo "127.0.1.1 $NOMBRE.int.litoralcafe.mx $NOMBRE" >> /etc/hosts

echo "==> Usuario ansible"
id ansible &>/dev/null || useradd -m -s /bin/bash ansible
echo 'ansible ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/ansible
chmod 440 /etc/sudoers.d/ansible
install -d -m 700 -o ansible -g ansible /home/ansible/.ssh
: > /home/ansible/.ssh/authorized_keys
for u in "$@"; do
  echo "    llaves de github.com/$u"
  curl -fsSL "https://github.com/$u.keys" >> /home/ansible/.ssh/authorized_keys
done
chown ansible:ansible /home/ansible/.ssh/authorized_keys
chmod 600 /home/ansible/.ssh/authorized_keys
[[ -s /home/ansible/.ssh/authorized_keys ]] || { echo "No se descargó ninguna llave"; exit 1; }

if [[ -n "${IP_FICHA:-}" ]]; then
  echo "==> IP de la ficha en el adaptador puente"
  # El segundo adaptador Ethernet (el primero es NAT con internet)
  IFACE="${IFACE:-$(ls /sys/class/net | grep -E '^(en|eth)' | sort | sed -n 2p)}"
  [[ -n "$IFACE" ]] || { echo "No encontré un segundo adaptador. Agrega uno en modo Puente o define IFACE=..."; exit 1; }
  NAT_IFACE="${NAT_IFACE:-$(ls /sys/class/net | grep -E '^(en|eth)' | sort | sed -n 1p)}"
  [[ "$NAT_IFACE" != "$IFACE" ]] || { echo "IFACE y NAT_IFACE son la misma tarjeta ($IFACE)"; exit 1; }

  if systemctl is-active --quiet NetworkManager; then
    # Instalación con escritorio: NetworkManager toma ambas tarjetas (a veces solo la puente,
    # con DHCP del router). Dejamos la NAT a NetworkManager y la puente a ifupdown.
    echo "==> NetworkManager: $NAT_IFACE por DHCP (NAT), $IFACE fuera de NetworkManager"
    if ! nmcli -g NAME connection show | grep -qx raiz-nat; then
      nmcli connection add type ethernet ifname "$NAT_IFACE" con-name raiz-nat \
        ipv4.method auto connection.autoconnect yes connection.autoconnect-priority 100 >/dev/null
    fi
    nmcli -g NAME connection show --active | grep -qx raiz-nat || nmcli connection up raiz-nat >/dev/null
    install -d /etc/NetworkManager/conf.d
    printf '[keyfile]\nunmanaged-devices=interface-name:%s\n' "$IFACE" > /etc/NetworkManager/conf.d/raiz-lan.conf
    # Borra los perfiles de NetworkManager atados a la tarjeta puente (p. ej. "Wired connection 1")
    nmcli -g UUID connection show | while read -r uuid; do
      [[ "$(nmcli -g connection.interface-name connection show "$uuid")" == "$IFACE" ]] && nmcli connection delete "$uuid" >/dev/null
      [[ "$(nmcli -g GENERAL.DEVICES connection show "$uuid" 2>/dev/null)" == "$IFACE" ]] && nmcli connection delete "$uuid" >/dev/null
      true
    done
    nmcli general reload conf 2>/dev/null || systemctl reload NetworkManager
    nmcli device set "$IFACE" managed no
    # Quita lo que dejó NetworkManager (p. ej. la IP del router) pero no la de la ficha
    for dir in $(ip -4 -o addr show dev "$IFACE" scope global | awk '{print $4}'); do
      [[ "$dir" == "$IP_FICHA/16" ]] || ip addr del "$dir" dev "$IFACE"
    done
  fi

  cat > /etc/network/interfaces.d/raiz-lan <<EOF2
# Red del equipo RAIZ: todo 10.10.0.0/16 en el mismo segmento (laboratorio)
auto $IFACE
iface $IFACE inet static
    address $IP_FICHA/16
EOF2
  ifdown "$IFACE" 2>/dev/null || true
  ifup "$IFACE"
  echo "    $NOMBRE responde en $IP_FICHA ($IFACE)."
fi

if [[ "$MODO" == tailscale || "$MODO" == dev ]]; then
  echo "==> Tailscale"
  command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
  if tailscale status >/dev/null 2>&1; then
    echo "    ya está en la tailnet; no se vuelve a unir"
  else
    tailscale up --authkey="$TS_AUTHKEY" --hostname="$NOMBRE" --advertise-tags=tag:raiz
  fi
  unset TS_AUTHKEY
  echo "    IP de Tailscale: $(tailscale ip -4)"
fi
systemctl enable --now ssh
echo; echo "Listo: $NOMBRE preparada."
