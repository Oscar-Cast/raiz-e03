# VMware Workstation: VMs de Abdel desde código (U6)

Crea hq-xal-hv01 (Proxmox VE), ben-coa-srv01, ben-coa-mail01 y ben-coa-nas01 sin pasos a mano:
de un `.vmx` inexistente a una VM con su IP de la ficha, el usuario `ansible` y (en `dev`) dentro de
la tailnet, lista para `make aplicar`. Misma interfaz que las otras laptops (#80). Dueño: Abdel
(ADR 0011).

| Archivo | Qué es |
|---|---|
| `maquinas.psd1` | CPU, RAM, disco, discos extra y llaves de GitHub de cada VM (la IP sale de `inventario/hosts.yml`) |
| `construir-isos.sh` | Construye las dos ISOs desatendidas a partir de las oficiales (una vez) |
| `debian/preseed.cfg`, `debian/grub.cfg` | Instalación desatendida de Debian 13 |
| `proxmox/answer.toml`, `proxmox/primer-arranque.sh` | Instalación automática de Proxmox VE |
| `guest/` | Lo que se copia dentro de cada VM: `raiz-primer-arranque` (+ unidad systemd) e `instalar.sh` |
| `crear-vm.ps1` | Crea la VM, la instala, la prepara y mide cada fase (`tiempos.csv`) |
| `lanzar-remoto.ps1` | Llama a `crear-vm.ps1` por SSH dentro de la sesión de escritorio (orquestador, #72) |
| `destruir-vm.ps1` | Apaga y borra una VM creada por `crear-vm.ps1` (pide confirmación) |
| `reconstruir-vm.ps1` | Destruir + crear en un paso, con el RTO en `reconstrucciones.csv` (simulacro, contrato #83) |

## Cómo funciona

1. **ISOs** (`construir-isos.sh`, en WSL): a la ISO oficial de Debian 13 se le agrega el preseed, un
   menú GRUB que arranca solo y la carpeta `/raiz` (`guest/` + `scripts/preparar-vm-debian.sh`).
   La de Proxmox se prepara con `proxmox-auto-install-assistant` (answer.toml + primer arranque,
   que lleva `guest/` empaquetado). La contraseña de root se pide sin eco al construir y solo entra
   su hash; ni la contraseña ni el hash están en el repo. **Las ISOs llevan ese hash: no se
   comparten.**
2. **VM** (`crear-vm.ps1`, en Windows): escribe el `.vmx` (adaptador 1 NAT, adaptador 2 puente,
   `vmxnet3`, EFI, SCSI LSI Logic en la ranura PCI 16 → `pci-0000:00:10.0`, que es la ruta que usa
   `inventario/host_vars/ben-coa-nas01.yml`), crea los discos con `vmware-vdiskmanager` y arranca
   con la ISO. El instalador termina apagando la VM.
3. **Preparación**: el script desconecta la ISO, enciende la VM y le pasa por *guestinfo*
   (`vmrun writeVariable … guestVar`) el modo, la IP de la ficha, los usuarios de GitHub, la llave
   de Tailscale (solo `dev`) y, al final, el nombre. Dentro, `raiz-primer-arranque.service` los lee
   con `vmware-rpctool`, los valida, borra la llave de guestinfo, ejecuta `preparar-vm-debian.sh`
   con `MODO` e `IP_FICHA`, comprueba la IP (y Tailscale en `dev`) y responde en
   `guestinfo.raiz.estado` (`listo ficha=<ip>(<nic>) ts=<ip>` o `error <motivo>`) y la huella SSH en
   `guestinfo.raiz.huella`. Después la unidad se desactiva y, si quedó lista, se borra: no vuelve a
   correr como root. La llave nunca se escribe en la ISO ni en el `.vmx`, y `crear-vm.ps1` la
   sobrescribe en guestinfo al terminar aunque falle o se interrumpa.

## Uso

Una vez, en WSL (necesita `xorriso`, `proxmox-auto-install-assistant` y `openssl`):
```
bash aprovisionamiento/vmware/construir-isos.sh <debian-13.x-amd64-DVD-1.iso> <proxmox-ve_9.x.iso> \
  "/mnt/c/Users/<tú>/Documents/Virtual Machines/isos-raiz"
```
Por cada VM, en PowerShell (llave de Tailscale reutilizable, `tag:raiz`, caducidad corta):
```
$env:TS_AUTHKEY = '<SECRETO>'
.\aprovisionamiento\vmware\crear-vm.ps1 -Nombre ben-coa-nas01            # dev (por omisión)
.\aprovisionamiento\vmware\crear-vm.ps1 -Nombre ben-coa-nas01 -Modo lan  # sin Tailscale ni llave
```
Antes, en `dev`: la VM vieja apagada y su equipo borrado en la consola de Tailscale (si no, la nueva
entra como `<host>-1`). Al final el script imprime la huella SSH: compárala con la que vea ctl01.
Después siguen los pasos 3 y 5 de `docs/runbook.md` desde ctl01. Opcionales: `-UsuariosGitHub`
(en lugar de los de `maquinas.psd1`) y `-RedPuente VMnetN` (si el puente automático elige otra
tarjeta).

**Desde otra laptop por SSH (orquestador, `crear-todo.ps1` del #72):** una sesión SSH a Windows no
tiene escritorio, y ahí `vmrun start … gui` no regresa mientras la VM siga encendida (en la prueba
del 11-dic la instalación terminó y se apagó sola, pero el segundo arranque dejó el script esperando
y la VM se quedó en `esperando`). Por eso `crear-vm.ps1` se niega a correr sin escritorio, y por SSH
se usa `lanzar-remoto.ps1` con los mismos parámetros (mismo diseño que `aprovisionamiento/windows/`).
Además, `crear-vm.ps1` lanza `vmrun start` desacoplado, en su propia consola, y solo espera a que la
VM aparezca en `vmrun list`: dentro de la tarea, `vmrun` también se quedaba hasta que la VM se
apagaba y al hacerlo cerraba la consola compartida, matando al script (`0xC000013A`).
```bash
printf 'TS_AUTHKEY=%s\n' "$llave" |
  ssh abdel@loki "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\abdel\raiz-e03\aprovisionamiento\vmware\lanzar-remoto.ps1 -Nombre ben-coa-nas01 -SecretosPorEntrada"
```
1. Cifra la llave con DPAPI (solo este usuario en este equipo la descifra) y la guarda con los
   parámetros en `%LOCALAPPDATA%\raiz\remoto\<trabajo>`, que solo leen el usuario y SYSTEM.
2. Registra la tarea `\RAIZ\crear <trabajo>` de tipo *Interactive*: corre en la sesión de escritorio
   ya iniciada (bloqueada sirve), sin guardar la contraseña de Windows, y la dispara.
3. La tarea lee el archivo, **lo borra** (también si falla) y llama a `crear-vm.ps1`; la VM abre su
   ventana en el escritorio y sigue viva aunque se cierre SSH.
4. El avance se ve por SSH; al terminar borra la tarea y sale con el código de `crear-vm.ps1`.

Al empezar limpia restos de un lanzamiento cortado. Si la sesión de Abdel no está iniciada, la tarea
no arranca y el script lo dice en menos de un minuto.

**Reconstruir una VM (simulacro de la defensa):** borra la creada por `crear-vm.ps1` (si existe), la
vuelve a crear y anota destruir/crear/total en `reconstrucciones.csv`. Pide confirmación una vez.
**Un agente (Claude) nunca usa `-Confirm:$false`**: la confirmación es de la persona (regla 7).
```
$env:TS_AUTHKEY = '<SECRETO>'
.\aprovisionamiento\vmware\reconstruir-vm.ps1 -Nombre ben-coa-nas01
```

**Prueba sin tocar nada del equipo** (sin Tailscale ni llaves; nombre fuera del inventario):
```
.\aprovisionamiento\vmware\crear-vm.ps1 -Nombre ben-hua-nas99 -Perfil ben-coa-nas01 -Prueba
.\aprovisionamiento\vmware\destruir-vm.ps1 -Nombre ben-hua-nas99
```
En modo prueba la VM responde `prueba discos=<N> red=<tarjetas> puente=<nic> [vmbr0=<nic>] os=<versión>`
y no queda preparada. En `-Prueba` el nombre no puede estar en el inventario, y fuera de `-Prueba`
`-Perfil` no se acepta (así no se crea una VM con el nombre de la de otra laptop).

Las VMs nuevas van a `Documents\Virtual Machines\raiz\<host>` con la marca `creada-por-crear-vm.txt`;
`destruir-vm.ps1` solo borra carpetas con esa marca, así que las hechas a mano no se tocan. Si PowerShell bloquea el script por venir de `\\wsl.localhost`, ejecútalo con
`powershell -ExecutionPolicy Bypass -File …`.

## Si algo falla

- **La instalación no termina**: la ventana de VMware muestra en qué pantalla se quedó el instalador.
- **`error …` o se queda en `esperando`**: dentro de la VM (consola, root),
  `/var/log/raiz-primer-arranque.log`. La unidad ya se desactivó: lo más simple es destruir y volver
  a crear. Para reintentar en la misma VM: `systemctl enable --now raiz-primer-arranque` y volver a
  pasar los datos con `vmrun writeVariable`.
- **hv01**: el primer arranque de Proxmox deja su registro en `/root/primer-arranque.log`.
