# Runbook

Cómo reconstruir RAÍZ desde cero (U8, #31) y qué hacer ante los incidentes que ya vimos. Todos los
comandos `make` se ejecutan en **hq-xal-ctl01**, en `~/raiz-e03`, y solo los ejecuta el orquestador.
Las contraseñas se escriben aquí como `<SECRETO>`.

## Antes de empezar

| Qué | Dónde / cómo |
|---|---|
| `.vault_pass` | En ctl01, en la raíz del repo (0600, ignorado por git). Se comparte por un canal privado, nunca por el repo ni por issues. |
| Herramientas de ctl01 | `make verificar`. En una sesión SSH no interactiva hace falta `export PATH="$HOME/.local/bin:$PATH"`; si no, no se encuentra `ansible`. |
| Colecciones | `make deps` (incluye `middleware_automation.keycloak`, que usa el rol `idp`). |
| Azure | `az login` en ctl01. El estado de Terraform (`aprovisionamiento/nube/terraform.tfstate`) vive solo en ctl01: no se borra. |
| Entorno | `ENTORNO=dev` (Tailscale, cada quien en su casa) o `ENTORNO=final` (las IPs de la ficha, las tres laptops en la misma red). |

## Reconstruir desde cero (demostración para el auditor)

### 1. VMs locales (cada quien en su laptop, según `anfitrion` en `inventario/hosts.yml`)

| Laptop | VMs |
|---|---|
| orquestador | hq-xal-ctl01, hq-xal-mon01, hq-xal-ldap01, hq-xal-idp01 |
| abdel | hq-xal-hv01 (Proxmox), ben-coa-srv01, ben-coa-mail01, ben-coa-nas01 |
| fatima | ben-cor-dc01, ben-cor-mail01 (Windows Server 2025) |

- **Debian 13:** `aprovisionamiento/virtualbox/crear-vm-debian.ps1` (instalación desatendida con la
  plantilla preseed). Crea el adaptador 1 NAT, con SSH redirigido a `127.0.0.1:<PuertoSsh>`, y el
  adaptador 2 Puente. Si ya existe una VM con ese nombre, se detiene sin tocarla.
  ```
  .\aprovisionamiento\virtualbox\crear-vm-debian.ps1 -Nombre hq-xal-mon01 -PuertoSsh 2223 `
     -Usuario <usuario> -Contrasena '<SECRETO>' -UsuariosGitHub <tu-usuario-github> `
     -Iso <ruta>\debian-13.x-amd64-DVD-1.iso -Puente '<tarjeta de red>'
  ```
- **Windows Server 2025** y **Proxmox (hv01):** se instalan a mano con los mismos dos adaptadores.
- No cambies la red desde la interfaz de VirtualBox después de crearla: el adaptador 1 es NAT y el 2
  es Puente.
- Discos del NAS: ben-coa-nas01 necesita sus discos extra para el RAID (ver
  `configuracion/almacenamiento/`).

### 2. Preparar cada VM (dentro de la VM, como root / Administrador)

- Debian: `scripts/preparar-vm-debian.sh <host> <usuarios-github...>`
  - `lan`: `MODO=lan IP_FICHA=<ip de la ficha> bash preparar-vm-debian.sh ...`
  - `dev`: `export TS_AUTHKEY='<SECRETO>'` antes de ejecutarlo; la VM entra a la tailnet con `tag:raiz`.
  - Usa `su -` (con guion): sin el guion, el PATH no trae `/usr/sbin`.
- Windows: `.\preparar-vm-windows.ps1 -Nombre <host> -UsuariosGitHub <a>,<b> [-IpFicha <ip>]`.
  Para `dev`, instala Tailscale y corre `tailscale up --authkey=<SECRETO> --hostname=<host> --advertise-tags=tag:raiz`.
- **Llaves en el usuario `ansible`** (decisión del equipo): ctl01 solo lleva la del orquestador; las
  Windows llevan la del orquestador y la de Fátima; mon01, ldap01 e idp01 llevan las de los tres.
  Cada llave en `ansible` equivale a root.

### 3. Huellas SSH y nombres en Tailscale (desde ctl01)

`ansible.cfg` tiene `host_key_checking = True`. Una VM recreada tiene una huella nueva, y SSH la
rechaza con `REMOTE HOST IDENTIFICATION HAS CHANGED`. Por cada VM recreada:
```
ssh-keygen -R <host>; ssh-keygen -R <ip de la ficha>     # quita la huella vieja
ssh ansible@<host> true                                 # acepta la nueva (compárala con la de la VM)
```
En `dev`, borra antes la máquina vieja en la consola de Tailscale. Si no, la nueva se registra como
`<host>-1` y el inventario no la encuentra.

### 4. Nube

```
make nube-plan            # revisa qué se va a crear
make nube-aplicar         # VNet, nube-app01 y nube-db01 con sus etiquetas (proyecto, equipo, sitio, responsable, expira)
make nube-tailscale       # imprime un enlace de login por VM: apruébalo en el navegador
```
`nube-tailscale` no usa authkey: corre `tailscale up` dentro de cada VM con `az vm run-command`, y
alguien aprueba cada máquina en la consola.

### 5. Configuración

```
make ping ENTORNO=<dev|final>       # las 12 deben responder (las Windows tardan unos minutos en abrir el 22)
make aplicar ENTORNO=<dev|final>    # todo el inventario, en el orden de configuracion/site.yml
make aplicar ENTORNO=<dev|final>    # 2.ª corrida: todas con changed=0 (idempotencia)
```
- `site.yml` ya trae el orden correcto: base común → LDAP → AD → IdP → NAS → hipervisor → correo
  Linux → correo Windows → base de datos → portal → agente de monitoreo (todas las Linux) → monitoreo.
- Algunas tareas leen datos de otra VM, así que **todas tienen que estar encendidas**:
  - el portal (nube-app01) copia la CA de idp01;
  - el monitoreo (mon01) copia la CA de idp01 y la del correo de ben-coa-mail01.
- Las claves que se generan en el host no se respaldan en el repo: la cookie del portal, la de
  mod_auth_openidc y el secreto de `raiz-bajas` en idp01. Una VM recreada genera claves nuevas;
  las sesiones abiertas se pierden, y eso es lo esperado.

### 6. Verificaciones

```
make verificar-servicios ENTORNO=<dev|final>   # debe terminar con "OK: monitoreo, NAS, hipervisor, AD y portal funcionan"
make carga SERVICIO=portal|nas|ad              # opcional: pruebas de carga (U2, docs/pruebas-carga/)
```
Además, revisa a mano:
- Prometheus en `https://hq-xal-mon01` (login con una cuenta de `ti` y su OTP): todos los objetivos
  en `up`.
- El portal en `http://nube-app01` (`/salud` 200, consulta pública de un lote).
- `pruebas/monitoreo-alerta.yml`: al apagar una VM se dispara `HostCaido` y llega el correo a `ti@`.

## Destruir

**Explícalo al equipo y espera la confirmación antes de ejecutar cualquiera de estos comandos.**
- Nube: `make nube-destruir` y luego borrar `nube-app01` y `nube-db01` en la consola de Tailscale.
  Se pierden los datos de PostgreSQL: al arrancar con la base vacía, el portal vuelve a cargar los
  lotes de demostración (`contenedores/portal/app/main.py`).
- VMs locales: apagar y eliminar desde VirtualBox, y quitar las máquinas en la consola de Tailscale.
- Pausa sin destruir (para ahorrar crédito): `az vm deallocate -g RAIZ-E03-NUBE-RG -n <vm>`; para
  volver, `az vm start`. Las VMs locales se apagan por ACPI. Al encender, primero ctl01, luego
  ldap01, idp01 y mon01, y al final la nube.

## Incidentes frecuentes

| Síntoma | Causa | Solución |
|---|---|---|
| `ansible: orden no encontrada` por SSH a ctl01 | `~/.local/bin` no está en el PATH no interactivo | `export PATH="$HOME/.local/bin:$PATH"` |
| `couldn't resolve module ... keycloak_*` | community.general 14 movió los módulos de Keycloak | `make deps` (trae `middleware_automation.keycloak`) |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | La VM se recreó | Paso 3: `ssh-keygen -R` |
| Una Windows sale `UNREACHABLE` justo después de encender | OpenSSH tarda en abrir el 22 | Espera unos minutos y repite `make ping` |
| `make aplicar` falla en el portal o en el monitoreo al copiar una CA | idp01 o ben-coa-mail01 están apagadas | Enciéndelas y repite |
| Keycloak responde `Invalid parameter: redirect_uri` | El callback no está registrado en el cliente (rol `idp`) | Revisa `docs/contratos/oidc.md` y aplica `idp` desde `main` |
| Una tarea `copy` falla con `'ansible_managed' is undefined` | `ansible_managed` solo existe en `template` (ansible-core 2.19+) | Usa una plantilla o un comentario literal |
| Prometheus ya no se ve en el 9090 | Desde el #55, solo escucha en 127.0.0.1 | Usa `https://hq-xal-mon01` o `ssh -L 9090:127.0.0.1:9090 hq-xal-mon01` |
| hv01 (Proxmox) se queda sin red después de preparar la VM | Se instaló `ifupdown`, que desinstala `ifupdown2` | `preparar-vm-debian.sh` ya lo evita; nunca instales `ifupdown` a mano en Proxmox |
