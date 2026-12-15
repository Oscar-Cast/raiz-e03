#!/usr/bin/env bash
# Corre UNA vez dentro de la VM recién instalada (unidad raiz-primer-arranque.service).
# Espera a que crear-vm.ps1 le pase los datos por guestinfo de VMware (vmrun writeVariable
# guestVar) y ejecuta preparar-vm-debian.sh. Así la llave de Tailscale nunca queda en la ISO
# ni en el .vmx: solo vive en memoria mientras se usa.
#
#   guestinfo.raiz.host     nombre de la ficha (p. ej. ben-coa-nas01); se escribe al último
#   guestinfo.raiz.modo     dev | lan | prueba (prueba: solo comprueba la instalación)
#   guestinfo.raiz.ip       IP de la ficha (inventario/hosts.yml) → IP_FICHA
#   guestinfo.raiz.github   usuarios de GitHub cuyas llaves van al usuario ansible
#   guestinfo.raiz.authkey  llave de Tailscale con tag:raiz (solo dev)
#
# Responde en guestinfo.raiz.estado: esperando | preparando | listo ... | prueba ... | error ...
# y en guestinfo.raiz.huella la huella ED25519 del servidor SSH.
# Pase lo que pase, al terminar se desactiva: no vuelve a correr como root en otro arranque
# (cualquier proceso de la VM puede escribir guestinfo con vmware-rpctool).
set -uo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
exec >>/var/log/raiz-primer-arranque.log 2>&1
echo "=== $(date -Is) inicio"

leer() { local v; v="$(vmware-rpctool "info-get guestinfo.raiz.$1" 2>/dev/null)" || v=""; [[ "$v" == - ]] && v=""; printf '%s' "$v"; }
poner() { vmware-rpctool "info-set guestinfo.raiz.$1 $2" >/dev/null 2>&1 || true; }
estado() { echo "estado: $*"; poner estado "$*"; }
terminar() {   # $1 = código de salida
  systemctl disable raiz-primer-arranque.service >/dev/null 2>&1 || true
  if [[ "$1" -eq 0 && "$modo" != prueba ]]; then
    rm -f /etc/systemd/system/raiz-primer-arranque.service /usr/local/sbin/raiz-primer-arranque
    systemctl daemon-reload || true
  fi
  echo "=== $(date -Is) fin ($1)"
  exit "$1"
}

modo=""
estado esperando
host=""
until [[ -n "$host" ]]; do sleep 5; host="$(leer host)"; done
modo="$(leer modo)"
[[ "$modo" =~ ^(dev|lan|prueba)$ ]] || { estado "error modo-no-valido"; terminar 1; }
[[ "$host" =~ ^(hq-xal|ben-coa|ben-hua|ben-cor|nube)-[a-z]+[0-9]{2}$ ]] || { estado "error nombre-no-valido"; terminar 1; }

# Tarjeta puente: la segunda Ethernet (la misma regla que preparar-vm-debian.sh)
puente=$(ls /sys/class/net | grep -E '^(en|eth)' | sort | sed -n 2p)

if [[ "$modo" == prueba ]]; then
  discos=$(ls /dev/disk/by-path 2>/dev/null | grep -c -- '-scsi-0:0:[0-9]*:0$' || true)
  red=$(ls /sys/class/net | grep -E '^(en|eth)' | tr '\n' ' ')
  extra=""
  [[ -d /sys/class/net/vmbr0/brif ]] && extra=" vmbr0=$(ls /sys/class/net/vmbr0/brif | tr '\n' ' ' | xargs)"
  poner huella "$(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub 2>/dev/null)"
  estado "prueba discos=$discos red=$(echo $red | tr ' ' ',') puente=$puente$extra os=$(. /etc/os-release; echo "$ID-$VERSION_ID")"
  terminar 0
fi

IP_FICHA="$(leer ip)"
usuarios="$(leer github)"
[[ "$IP_FICHA" =~ ^10\.10\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || { estado "error ip-no-valida"; terminar 1; }
[[ -n "$usuarios" ]] || { estado "error faltan-usuarios"; terminar 1; }
for u in $usuarios; do
  [[ "$u" =~ ^[A-Za-z0-9-]+$ ]] || { estado "error usuario-no-valido"; terminar 1; }
done
if [[ "$modo" == dev ]]; then
  TS_AUTHKEY="$(leer authkey)"
  poner authkey -   # ya la tenemos; fuera de guestinfo cuanto antes
  [[ "$TS_AUTHKEY" == tskey-* ]] || { estado "error falta-authkey"; terminar 1; }
  export TS_AUTHKEY
fi
export IP_FICHA MODO="$modo"

estado preparando
# shellcheck disable=SC2086  # los usuarios van separados por espacios a propósito
bash /usr/local/sbin/preparar-vm-debian.sh "$host" $usuarios
rc=$?
unset TS_AUTHKEY
[[ $rc -eq 0 ]] || { estado "error preparar=$rc"; terminar "$rc"; }

# Comprobaciones de "listo": IP de la ficha puesta y, en dev, dentro de la tailnet
ip -4 -o addr show dev "$puente" | grep -q " inet $IP_FICHA/" || { estado "error sin-ip-ficha"; terminar 1; }
respuesta="listo ficha=$IP_FICHA($puente)"
if [[ "$modo" == dev ]]; then
  ts=$(tailscale ip -4 2>/dev/null | head -1)
  [[ -n "$ts" ]] || { estado "error sin-tailscale"; terminar 1; }
  respuesta="$respuesta ts=$ts"
fi
install -d /var/lib/raiz && date -Is > /var/lib/raiz/preparada
poner huella "$(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub)"
estado "$respuesta"
terminar 0
