# ADR 0012 — DNS interno de `int.litoralcafe.mx` en un contenedor LXC del hipervisor

- Estado: propuesto
- Fecha: 2026-12-11
- Autor: Abdel

## Contexto
El enunciado (sección 3, U6) pide que **al menos tres servicios corran en contenedores**. Hoy hay
dos: Keycloak (Podman, hq-xal-idp01) y el portal (Docker Compose, nube-app01). El LXC
`hq-xal-srv01` que el rol `proxmox` crea en hq-xal-hv01 (ADR 0005, #29) existía, pero no ofrecía
ningún servicio (issue #75).

La ficha da el servicio que falta. El servidor heredado de cada sitio daba "archivos, impresión y
**DNS local**" (sección 5), y la zona interna es **`int.litoralcafe.mx`** (6.4). Sin embargo,
nadie la publica. Los roles la usan en nombres y certificados
(`hq-xal-mon01.int.litoralcafe.mx`, callback OIDC del monitoreo) y el README del monitoreo pide
entradas en `hosts` "mientras no estén en el DNS interno". Los archivos ya los cubre el NAS (U4).
El DNS es lo que quedaba del servidor heredado, y el incidente de U6 (el servidor físico de
Coatepec falla dos veces en una semana) es justo el motivo para sacarlo de hardware dedicado.

## Decisión
**unbound** (Debian 13 main) dentro del contenedor `hq-xal-srv01` (vmid 100), configurado por el
mismo rol `proxmox` que crea el contenedor:

- **Zona generada del inventario**: un registro A y su PTR por cada host con `ip_ficha`
  (`inventario/hosts.yml`) y por cada contenedor de `hv_contenedores`, más SOA y NS. Agregar un
  host al inventario y aplicar el rol basta; no se editan zonas a mano.
- **Nombres de internet**: se reenvían, no se resuelven desde la raíz. La red del laboratorio no
  deja llegar a los servidores raíz (probado: `dig @198.41.0.4` agota el tiempo; `1.1.1.1`
  responde). Por omisión se reenvía al resolvedor que el contenedor recibe por DHCP, que funciona
  en cualquier red, incluida la de la escuela.
- **Sin validación DNSSEC propia en el laboratorio.** El DNS del NAT de VMware no entrega las
  pruebas NSEC de las zonas sin firmar, y con validación `github.com` o `deb.debian.org` dan
  SERVFAIL (probado). Se valida solo si se fijan resolvedores propios (`hv_dns_reenviadores`).
- **Configuración por `pct exec`/`pct push` desde el hipervisor.** El contenedor no entra al
  inventario (que es del orquestador) ni necesita SSH propio. El archivo se genera en hv01 y se
  empuja solo si su SHA-256 cambió: la 2.ª corrida da `changed=0`.
- **Red**: solo en `final` (hardware real) el contenedor usa su IP de la ficha, `10.10.1.15`. En
  el laboratorio (`dev` y `lan`) `vmbr0` sale por el NAT de VMware: el contenedor toma IP por DHCP
  (es lo único que le da internet) y **hv01 publica su propio puerto 53** con nftables (DNAT +
  enmascarado, tabla propia `ip raiz_dns`). Así los clientes y el monitoreo lo usan como
  `hq-xal-hv01:53` (Tailscale en `dev`, `10.10.1.14` en `lan`).
- **Monitoreo**: blackbox pregunta `hq-xal-mon01.int.litoralcafe.mx` y exige la IP del inventario
  (`mon_servicios_dns`). Si falla 2 minutos, alerta **`DnsCaido`** (crítica).
- **Verificación**: `pruebas/verificaciones/dns.yml` (dentro de `make verificar-servicios`).

**Por qué un LXC cuenta como "servicio en contenedor".** Un contenedor LXC y uno de Docker o
Podman usan los mismos mecanismos del kernel: namespaces (procesos, red, montajes, usuarios) y
cgroups para limitar CPU y memoria. Comparten el kernel del anfitrión; no son una VM. La diferencia
es de uso, no de aislamiento: LXC es un contenedor de sistema (arranca su propio init y se
administra como un servidor pequeño) y Docker o Podman son contenedores de aplicación (un proceso
por imagen). Para un servicio de infraestructura de larga vida, con su configuración y su IP de la
ficha, el contenedor de sistema es lo natural, y además es el tipo que trae Proxmox, el hipervisor
elegido (ADR 0005). En el proyecto hay de los dos tipos: Keycloak (idp01) y Grafana (mon01, ADR
0013) corren en Podman.

## Alternativas consideradas
- **Pasar una pieza del monitoreo a contenedor en mon01** (opción 2 del #75). Sumaba un contenedor
  sin aportar un servicio nuevo, y mon01 es una VM del orquestador.
- **BIND9** en lugar de unbound. Es más completo (transferencias de zona, DDNS), pero aquí basta
  una zona estática generada y un resolvedor. unbound hace las dos cosas con un solo archivo, y el
  equipo ya lo usa en el DNS de laboratorio del correo (ADR 0007).
- **Poner el contenedor en el inventario** con la conexión `community.proxmox.proxmox_pct_remote`.
  Habría que tocar `inventario/` (del orquestador) y agregar paramiko al nodo de control, y el
  resultado sería el mismo.
- **Tailscale dentro del contenedor.** Sería un nodo más que necesita su authkey en cada
  reconstrucción, y un LXC sin privilegios necesita `/dev/net/tun`. El DNAT en hv01 no necesita
  nada de eso.

## Consecuencias
- **Costo**: 512 MiB y 1 núcleo del hipervisor que ya existía; sin licencias.
- **Simulacro**: si el auditor destruye el contenedor, `make probar LIMITE=hq-xal-hv01` lo vuelve a
  crear (`contenedor.yml`), instala unbound y empuja la zona. Nada se hace a mano.
- **Laboratorio**: el DNAT apunta a la IP DHCP actual del contenedor. El NAT de VMware la conserva
  por MAC, pero si cambiara, el sondeo daría `DnsCaido` hasta la siguiente corrida del rol, que
  la corrige. hv01 queda con `net.ipv4.ip_forward=1` (necesario para el DNAT).
- Las VMs de los sitios lo usan como resolvedor en `lan`/`final` (rol `comun`, #95). En esos
  entornos, `ad.litoralcafe.mx` se reenvía al controlador de dominio (ben-cor-dc01, `forward-zone`
  con `domain-insecure`, #104), así el dominio de AD sigue resolviendo; en `dev` dc01 no está en la
  red de la ficha y no se reenvía. En `lan` el contenedor está tras el NAT de VMware (sin ruta a
  10.10.0.0/16): recibe una ruta a la red de la ficha por hv01, que la enmascara por su tarjeta de la
  ficha (`hv_dns_ruta_ficha`, revisión del #114). ben-coa-mail01 tiene su propio unbound y reenvía
  `int.litoralcafe.mx` a este DNS (#112).
