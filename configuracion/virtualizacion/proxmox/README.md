# Rol `proxmox` (U6 · hq-xal-hv01)

Deja el hipervisor tipo 1 de HQ-XAL configurado siempre igual y crea, de forma declarativa, los
contenedores que el equipo necesite. Atiende el incidente de U6 (el servidor físico de Coatepec
falla dos veces en plena cosecha): los servicios dejan de depender de una sola máquina física y se
pueden recrear desde código. Decisión del hipervisor en [ADR 0005](../../../docs/adr/0005-hipervisor-proxmox.md).

## Qué hace
1. Comprueba que el host sea Proxmox VE (`pveversion`). La instalación base la hace la ISO
   automática de Proxmox (`proxmox-auto-install-assistant`), no este rol.
2. Repositorios (rol aparte **`proxmox_repos`**, dependencia de este): `pve-no-subscription`
   activo; `pve-enterprise` y `ceph` (de pago) desactivados. Una instalación **nueva** de PVE 9
   trae los de pago activos y `apt update` falla con 401, así que `proxmox_repos` debe correr
   **antes** del rol `comun` (play temprano en `site.yml`). No usa apt, solo edita los `.sources`.
3. Descarga la plantilla LXC más reciente de **Debian 13** si no está en `local`.
4. Por cada elemento de `hv_contenedores`: lo crea si no existe (sin privilegios, `nesting=1`,
   arranque automático, llaves SSH del usuario `ansible` del hipervisor, etiquetas `raiz;u6`) y lo
   enciende si está apagado. **Nunca borra un contenedor.**
5. Red: solo en `final` el contenedor usa su `ip_ficha` con máscara /16; en el laboratorio
   (`dev` y `lan`) toma IP por DHCP, porque `vmbr0` sale por el NAT de VMware y es lo único que le
   da internet (`hv_red_ficha_entornos`). Si cambia el entorno, ajusta la red del contenedor
   existente conservando su MAC.
6. **DNS interno** ([ADR 0012](../../../docs/adr/0012-dns-interno-contenedor.md), issue #75) en
   cada contenedor con `servicio: dns` (hoy `hq-xal-srv01`), con `tasks/dns.yml`:
   - instala **unbound** y `dig` dentro del contenedor (`pct exec`);
   - genera la zona **`int.litoralcafe.mx`** desde el inventario (A y PTR de cada host con
     `ip_ficha` y de cada contenedor) y la empuja con `pct push` solo si su SHA-256 cambió;
   - reenvía los nombres de internet al resolvedor que el contenedor recibe por DHCP (la red del
     laboratorio no deja llegar a los servidores raíz) y, por eso, no valida DNSSEC por su cuenta
     salvo que se fijen `hv_dns_reenviadores`;
   - en `lan`/`final` reenvía **`ad.litoralcafe.mx`** al controlador de dominio ben-cor-dc01
     (`hv_dns_reenvios_zonas`, #104), para que las VMs que usan este DNS encuentren el dominio de AD.
     En `lan` el contenedor sale por el NAT de VMware, que no ve 10.10.0.0/16: recibe una ruta a la
     red de la ficha por hv01 (servicio `raiz-ruta-ficha` dentro del contenedor, reintenta hasta que
     el DHCP da dirección) y hv01 la enmascara por su tarjeta de la ficha (`hv_dns_ruta_ficha`);
   - en el laboratorio publica el 53 del propio hv01 hacia el contenedor (`tasks/dns-publicar.yml`:
     DNAT y enmascarado con la tabla nftables `ip raiz_dns`, e `ip_forward=1`).
   Lo vigila el rol `monitoreo` (`mon_servicios_dns`, alerta `DnsCaido`).

## Variables principales
| Variable | Por omisión |
|---|---|
| `hv_almacen_plantillas` / `hv_almacen_discos` | `local` / `local-lvm` |
| `hv_plantilla_patron` | `debian-13-standard_.*_amd64\.tar\.zst` |
| `hv_puente` / `hv_prefijo_ficha` | `vmbr0` / `16` |
| `hv_contenedores` | `100 hq-xal-srv01` (IP de la ficha 10.10.1.15): 512 MiB, 1 núcleo, 4 GB, `servicio: dns` |
| `hv_red_ficha_entornos` | `[final]` (dónde los contenedores usan su IP de la ficha) |
| `hv_dns_zona` / `hv_dns_ttl` | `int.litoralcafe.mx` / `300` |
| `hv_dns_clientes` | localhost, `10.10.0.0/16`, `10.20.0.0/16`, Tailscale y el NAT de VMware |
| `hv_dns_reenviadores` / `hv_dns_dnssec` | `[]` (= los del DHCP) / valida solo si hay reenviadores propios |
| `hv_dns_reenvios_zonas` / `hv_dns_reenvios_entornos` | `ad.litoralcafe.mx` → IP de la ficha de los hosts del grupo `ad` / `[lan, final]` |
| `hv_dns_ruta_ficha` / `hv_dns_red_ficha` | `true` en `lan` (hay reenvíos y el contenedor está tras el NAT) / `10.10.0.0/16` |
| `hv_dns_publicar` | `true` fuera de `final`: hv01 reenvía su 53 al contenedor |

Para agregar un contenedor, añade un elemento a `hv_contenedores` (vmid, nombre, ip_ficha,
memoria, nucleos, disco_gb) y ejecuta `make probar LIMITE=hq-xal-hv01`.

En `lan`/`final` el puente `hv_puente` debe estar conectado a la red de la ficha. En hardware real
`vmbr0` es la NIC de servidores; en el laboratorio VMware, `vmbr0` sale por NAT y la red de la
ficha llega por `ens192`, así que ahí la IP fija solo tiene sentido en la reconstrucción `final`.

## Secretos
Ninguno: el rol usa `pct`/`pveam` como root por SSH, sin la API ni tokens.

## Probar
```
make lint
make probar LIMITE=hq-xal-hv01             # dos veces; la segunda con changed=0
ansible-playbook pruebas/hv-contenedor.yml        # Debian 13, systemd sano y salida HTTP a internet
ansible-playbook pruebas/verificaciones/dns.yml   # zona completa (A y PTR), NXDOMAIN, internet y sondeo de Prometheus
ansible-playbook pruebas/hv-repos-desde-cero.yml  # simula PVE recién instalado: apt da 401 y proxmox_repos lo arregla
```
(Agrega `-e entorno=dev --vault-password-file .vault_pass` si trabajas por Tailscale.)

## Limitación del laboratorio
La laptop anfitriona tiene Hyper-V/WSL2 activos, así que VMware no ofrece virtualización anidada:
en hq-xal-hv01 **solo funcionan contenedores LXC**; las VMs KVM correrían emuladas. En hardware
real (o con la anidación activa) el mismo rol se extiende a VMs con `qm`.
