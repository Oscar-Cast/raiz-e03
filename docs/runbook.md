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

| Laptop | Hipervisor | VMs | Cómo se crean |
|---|---|---|---|
| orquestador | VirtualBox | hq-xal-mon01, hq-xal-ldap01, hq-xal-idp01 (hq-xal-ctl01 aparte, #72) | `crear-vm.ps1 -Nombre <host>`: crea **y prepara** sin entrar a la VM (#69) |
| abdel | **VMware Workstation** | hq-xal-hv01 (Proxmox), ben-coa-srv01, ben-coa-mail01, ben-coa-nas01 | `aprovisionamiento/vmware/crear-vm.ps1` |
| fatima | VirtualBox | ben-cor-dc01, ben-cor-mail01 (Windows Server 2025) | `aprovisionamiento/windows/crear-vm.ps1`: clon enlazado de la imagen base (#96) |

Las tres laptops siguen la **misma interfaz** (decisión en #80): `aprovisionamiento/<carpeta>/crear-vm.ps1
-Nombre <host> [-Prueba -Perfil <host>]`, secretos solo en variables de entorno, código de salida 0 =
VM preparada, y una línea por VM en `tiempos.csv` (`fecha,nombre,perfil,crear_s,instalar_s,preparar_s,total_s,estado`).

- **Debian 13 en VirtualBox (orquestador):** un comando por VM la crea, espera a que responda por
  SSH y la prepara (paso 2 incluido: usuario `ansible`, IP de la ficha y Tailscale):
  ```
  $env:RAIZ_VM_CONTRASENA = '<SECRETO>'; $env:TS_AUTHKEY = '<SECRETO>'
  powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\virtualbox\crear-vm.ps1 -Nombre hq-xal-mon01
  ```
  - `TS_AUTHKEY`: reutilizable, `tag:raiz`, caducidad corta. Viaja a la VM por la entrada estándar
    de ssh: no queda en la línea de comandos ni en disco. `-Modo lan` no la usa.
  - Tamaño, puerto NAT y llaves en `maquinas.psd1`; la IP de la ficha, de `inventario/hosts.yml`;
    la ISO, de Descargas; la tarjeta puente, la de hq-xal-ctl01 (`-Iso`/`-Puente` para cambiarlas).
  - Si la VM ya existe, no la toca y falla. `-SoloPreparar` repite solo la preparación (sin daño).
  - Borra antes la máquina vieja en la consola de Tailscale: si la nueva queda como `<host>-1`, el
    script falla y lo dice.
  - Prueba sin tocar nada del equipo: `-Nombre ben-hua-mon99 -Prueba -Perfil hq-xal-mon01` (sin IP
    de la ficha ni Tailscale, SSH en `127.0.0.1:2299`); después `VBoxManage unregistervm ben-hua-mon99 --delete`.
  - Tiempos en `%USERPROFILE%\VirtualBox VMs\tiempos.csv` (sirven para el RTO).
  - Por dentro usa `crear-vm-debian.ps1` (instalación desatendida con la plantilla preseed; adaptador
    1 NAT con SSH en `127.0.0.1:<PuertoSsh>`, adaptador 2 Puente). **No se usa para las VMs de Abdel.**
- **VMs de Abdel (VMware):** `aprovisionamiento/vmware/crear-vm.ps1` crea el `.vmx` y los discos,
  instala Debian 13 o Proxmox VE sin intervención y ejecuta dentro `preparar-vm-debian.sh` (paso 2)
  con la llave de Tailscale que recibe. Mide cada fase en `tiempos.csv`. Las ISOs desatendidas se
  construyen una vez con `construir-isos.sh`. Detalles en
  [aprovisionamiento/vmware/README.md](../aprovisionamiento/vmware/README.md).
  ```
  $env:TS_AUTHKEY = '<SECRETO>'
  .\aprovisionamiento\vmware\crear-vm.ps1 -Nombre ben-coa-nas01   # llaves de GitHub e IP de la ficha: maquinas.psd1 e inventario
  ```
  ben-coa-nas01 lleva un controlador SCSI con 4 discos extra (3 del RAID 5 y 1 de repuesto) en la
  ranura PCI 16. El rol `nas_raid` los busca por `/dev/disk/by-path` (`pci-0000:00:10.0`, en
  `inventario/host_vars/ben-coa-nas01.yml`). **Si el NAS se recrea en VirtualBox**, primero hay que
  cambiar `nas_raid_discos` y `nas_raid_repuestos` en ese archivo (en VirtualBox las rutas son
  `pci-0000:00:0d.0-ata-N`). Si no, el rol no encuentra los discos.
  `configuracion/virtualizacion/proxmox/README.md` también da por hecho VMware para hv01 (`vmbr0` por
  NAT y sin virtualización anidada por Hyper-V/WSL2).
- **Windows Server 2025 (laptop de Fátima):** `aprovisionamiento/windows/crear-vm.ps1 -Nombre <host>` clona
  la imagen base (`raiz-base-ws2025-core` para dc01, `-gui` para mail01), la renombra y la prepara con la IP
  de la ficha y Tailscale, sin entrar a ella. Las bases se crean una vez con `crear-base.ps1 -Tipo core|gui`.
  Desde ctl01 se lanza por SSH con `lanzar-remoto.ps1`. Detalles en
  [aprovisionamiento/windows/README.md](../aprovisionamiento/windows/README.md).
- No cambies la red desde la interfaz del hipervisor después de crear la VM: el adaptador 1 es NAT
  y el 2 es Puente.

### 2. Preparar cada VM (dentro de la VM, como root / Administrador)

- Debian en VirtualBox y las VMs de VMware: ya lo hizo su `crear-vm.ps1` (paso 1). Para las
  demás Debian:
  `scripts/preparar-vm-debian.sh <host> <usuarios-github...>`
  - **Siempre** `IP_FICHA=<ip de la ficha>`, también en `dev`: los roles la usan en todos los
    entornos (el rol `ldap` verifica binds en `ldap://<ip_ficha>`). Sin ella, `make aplicar` falla (#69).
  - `lan`: `MODO=lan IP_FICHA=<ip> bash preparar-vm-debian.sh ...`
  - `dev`: `export TS_AUTHKEY='<SECRETO>'` y `IP_FICHA=<ip> bash preparar-vm-debian.sh ...`; la VM
    entra a la tailnet con `tag:raiz`. Si ya está en la tailnet, no pide la llave.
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

Solo en `dev`: los roles de correo resuelven al aplicar la IP de Tailscale del otro servidor
(`correo_linux_windows_ips` y `correo_linux_ip_tailscale`, #65). Si ben-cor-mail01 o ben-coa-mail01
se registran como equipo nuevo, basta con volver a aplicar `correo_linux` y `correo_windows`. Si la
máquina vieja sigue en la consola, el nombre corto resuelve a su IP: el correo de Córdoba se rechaza
aunque la corrida pase.

### 4 a 6 en un comando: `make crear` (#72)

Con las VMs locales ya creadas (pasos 1 y 2), en ctl01:
```
make crear ENTORNO=dev CREADOS="<VMs locales recreadas>" [LIMITE='hq_xal:ben_coa:nube']
```
No pregunta nada: la authkey de Tailscale sale del vault (`vault_tailscale_authkey`, que se abre
con `.vault_pass`). Se pone una vez con `make vault-editar`: reutilizable, con `tag:raiz`. **Caduca a
los 90 días como máximo**: anota la fecha y renuévala antes (Settings → Keys de la consola). Para
una corrida suelta con otra llave, `read -rs TS_AUTHKEY; export TS_AUTHKEY` tiene prioridad.
Fases, cada una medida en `~/raiz-crear/tiempos.csv` y con su registro en `~/raiz-crear/`:
`nube` (terraform sin preguntas) → `tailnet` (nube con authkey; su llave SSH se lee por la API de
Azure y va directo a `known_hosts`) → `esperar` (responden todas las del inventario, o las de `LIMITE`; `configuracion/esperar.yml`) →
`aplicar` → `idempotencia` (segunda corrida: falla si algún host tiene `changed>0`) → `verificar`.
Se detiene en la primera fase que falle y dice cómo retomar (`DESDE=<fase>`). `CREADOS` borra la
huella vieja de esas VMs; la nueva se acepta la primera vez (`StrictHostKeyChecking=accept-new`:
nunca acepta una huella distinta de la guardada). Los pasos 4 a 6 de abajo son lo mismo, a mano.

### 4. Nube

```
make nube-plan            # revisa qué se va a crear
make nube-aplicar         # VNet, nube-app01 y nube-db01 con sus etiquetas (proyecto, equipo, sitio, responsable, expira)
make nube-tailscale       # con TS_AUTHKEY entra sola; sin ella imprime un enlace por VM para aprobarlo
```
`nube-tailscale` corre `tailscale up` dentro de cada VM con `az vm run-command` (sin SSH a internet).
Con `TS_AUTHKEY`, además escribe en `known_hosts` la llave SSH de cada VM leída por la API de Azure
y falla si la VM entra como `<host>-1`.

### 5. Configuración

```
make ping ENTORNO=<dev|final>       # las 12 deben responder (las Windows tardan unos minutos en abrir el 22)
make aplicar ENTORNO=<dev|final>    # todo el inventario, en el orden de configuracion/site.yml
make aplicar ENTORNO=<dev|final>    # 2.ª corrida: todas con changed=0 (idempotencia)
```
- `site.yml` ya trae el orden correcto: base común → LDAP → AD → IdP → NAS → hipervisor → correo
  Linux → correo Windows → base de datos → portal → agente de monitoreo (todas las Linux) → monitoreo.
- Algunas tareas leen datos de otra VM, así que **todas tienen que estar encendidas**:
  - idp01 y ben-coa-mail01 copian la CA de ldap01;
  - ben-cor-mail01 se une al dominio de ben-cor-dc01;
  - el portal (nube-app01) copia la CA de idp01;
  - el monitoreo (mon01) copia la CA de idp01 y la del correo de ben-coa-mail01.
- Las claves que se generan en el host no se respaldan en el repo: la cookie del portal, la de
  mod_auth_openidc y el secreto de `raiz-bajas` en idp01. Una VM recreada genera claves nuevas;
  las sesiones abiertas se pierden, y eso es lo esperado.
- El certificado del IdP es autofirmado y se genera de nuevo al recrear idp01. Por eso el portal y
  el monitoreo, que confían en él, tienen que aplicarse después (en `make aplicar` ya pasa así).
- Si cambian los nombres de mon01, borra `/etc/ssl/monitoreo/web.crt` para que el rol lo genere de
  nuevo con los nombres nuevos (ADR 0010).

### 5b. Contraseñas de las personas

El rol `ldap` no pone contraseña a las personas. Con ldap01 recién creada nadie puede entrar a
Prometheus ni al portal. En ldap01, como root, asígnala a cada cuenta que se vaya a usar en la
demostración (al menos una de `ti`, p. ej. `rsolis`):
```
ldappasswd -Q -Y EXTERNAL -H ldapi:/// -S "uid=rsolis,ou=xalapa,ou=personas,dc=litoralcafe,dc=mx"
```
`-S` la pide dos veces sin que quede en el historial. Pásale la contraseña a esa persona por un
canal privado. Las cuentas de `ti` configuran su OTP en el primer login (MFA obligatorio).

### 6. Verificaciones

```
make verificar-servicios ENTORNO=<dev|final>   # debe terminar con "OK: monitoreo, NAS, hipervisor, AD, LDAP, IdP, correo y portal funcionan"
make carga SERVICIO=portal|nas|ad              # opcional: pruebas de carga (U2, docs/pruebas-carga/)
```
Incluye LDAP (bind con StartTLS de `cn=idp` desde idp01), IdP (`.well-known` del realm y su
`issuer`) y correo (25 y 587 STARTTLS de ben-coa-mail01, 25 de ben-cor-mail01), todo de solo lectura.
Cada verificación también corre sola: `ansible-playbook pruebas/verificaciones/<servicio>.yml`. El
envío de punta a punta lo prueba `pruebas/monitoreo-alerta.yml` (abajo).

La verificación de LDAP oculta su salida porque lleva la contraseña. Para ver el error, repite el
bind a mano en idp01 (pide la contraseña de `cn=idp`, `vault_ldap_bind_idp_password`):
```
LDAPTLS_CACERT=/opt/keycloak/certs/ldap-ca.crt ldapwhoami -ZZ -x -W \
  -H ldap://<ip de la ficha de ldap01> -D cn=idp,ou=servicios,dc=litoralcafe,dc=mx
```

Para entrar con el navegador, la máquina desde donde se prueba tiene que resolver
`sso.litoralcafe.mx`. En `dev` no está en DNS: agrega a su archivo `hosts` la IP de Tailscale de
idp01 (la tabla completa está en el README del rol `monitoreo`, sección de `hosts`). Si no, el
login termina en un error de nombre.

Además, revisa a mano:
- Prometheus en `https://hq-xal-mon01` (login con una cuenta de `ti` y su OTP): todos los objetivos
  en `up`. Alertmanager solo se ve por túnel: `ssh -L 9093:127.0.0.1:9093 hq-xal-mon01`.
- El portal en `http://nube-app01` (`/salud` 200, consulta pública de un lote).
- `pruebas/monitoreo-alerta.yml`: al apagar una VM se dispara `HostCaido` y llega el correo a `ti@`.

## RTO por componente (#87)

Medido de punta a punta: desde que se destruye hasta que `make verificar-servicios` pasa, con
`make probar LIMITE=<host>` ×2 (la 2.ª con `changed=0`). La detección es el tiempo hasta que la
alerta queda *firing* en `https://hq-xal-mon01`. El detalle de cada caso para el simulacro está en
[`defensa.md`](defensa.md), sección 2.

| Componente | Cómo se detecta | Cómo se reconstruye | Detección | RTO medido | Fecha |
|---|---|---|---|---|---|
| Contenedor de Keycloak (idp01) | Sin sonda aún (contrato #107); falla el login | Vuelve solo (systemd + podman); confirmar con `make probar LIMITE=hq-xal-idp01` ×2 | — | **1 min 48 s** solo · **7 min 24 s** con verificación | 2026-12-11 |
| Despliegue del portal (nube-app01) | `ServicioWebCaido` | `make probar LIMITE=nube-app01` ×2 | 2 min 38 s | **6 min 8 s** en 200 · **11 min 3 s** con verificación | 2026-12-11 |
| Base de trazabilidad (nube-db01) | `ServicioWebCaido` (`base_de_datos: error`) | Restauración de esta página (`pg_restore` del respaldo) | 2–3 min | **≈ 3 s** la restauración (`make respaldo-probar`) | 2026-12-11 |
| Nube completa | `HostCaido` ×2 + `ServicioWebCaido` | `make crear ENTORNO=dev LIMITE=nube` | 2 min | **≈ 12–15 min** (de las fases del H2) | 2026-12-11 |
| HQ + BEN-COA + nube desde la nube vacía (H2) | — | `make crear ENTORNO=dev LIMITE='hq_xal:ben_coa:nube'` | — | **21 min 33 s** | 2026-12-11 |
| ben-coa-srv01 | `HostCaido` | `reconstruir-vm.ps1` (#81) + `make probar` ×2 | 2 min | **6 min 46 s** | 2026-12-10 |
| ben-coa-nas01 (incl. RAID) | `HostCaido` / `RaidDegradado` | `reconstruir-vm.ps1` + `make probar` ×2 | 2 min / 1 min | **6 min 53 s** | 2026-12-10 |
| ben-coa-mail01 | `HostCaido` | `crear-vm.ps1` (borrar antes el nodo en Tailscale) + `make probar` ×2; después aplicar mon01 (certificado del correo) | 2 min | **7 min 18 s** (VM 4:37 + aplicar 2:41) | 2026-12-15 |
| hq-xal-mon01 | La web del monitoreo no abre (no hay quien alerte) | `crear-vm.ps1 -Nombre hq-xal-mon01` + `make probar` ×2 | — | VM ≈ 9 min + aplicar (etapa 3 del #31) | 2026-12-09 |
| hq-xal-ldap01, hq-xal-idp01 (VM) | `HostCaido` | `crear-vm.ps1` + `make probar` ×2 + aplicar quien copia su CA; contraseñas de personas (5b) a mano | 2 min | Por medir (≈ 15–20 min) | — |
| hq-xal-hv01 / LXC hq-xal-srv01 | `DnsCaido` | `make probar LIMITE=hq-xal-hv01` ×2 + verificar | 2 min 36 s | **2 min 17 s** (≈ 4 min 53 s con la detección); hv01 completa sin medir | 2026-12-15 |
| ben-cor-dc01, ben-cor-mail01 | `HostCaido` | `lanzar-remoto.ps1` → `crear-vm.ps1` desde el clon (#96) + `make probar` ×2 | 2 min | VM **2 min 50 s** (prueba `ben-hua-dc99` por SSH); con el rol, sin medir | 2026-12-15 |

## Respaldo y restauración de la base de trazabilidad (#74, ADR 0015)

En nube-db01, a diario (01:30, o al encender si la nube estaba apagada): `pg_dump` → local, Blob y
NAS (cuando exista el recurso). Desde ctl01:

```
make respaldo-ahora ENTORNO=dev    # respaldo inmediato; termina en "OK: respaldo ... en N s"
make respaldo-probar ENTORNO=dev   # baja de Blob el último, lo restaura en una base temporal y compara lotes
```

**Restaurar de verdad** (la base se perdió o se dañó), en nube-db01 como root:
1. Detén el portal para que no escriba: en nube-app01, `cd /opt/portal && docker compose stop portal`.
2. Toma el respaldo más reciente de `/var/backups/trazabilidad/`. Si db01 es nueva, bájalo de Blob
   con las mismas dos llamadas de `/usr/local/sbin/raiz-respaldo-probar` (token de IMDS y GET del
   blob), o cópialo del NAS.
3. `runuser -u postgres -- dropdb trazabilidad && runuser -u postgres -- createdb -O portal trazabilidad`
4. `runuser -u postgres -- pg_restore --no-owner --role=portal -d trazabilidad <archivo>.dump`
5. Arranca el portal (`docker compose start portal`) y revisa `http://nube-app01/salud`.

Tiempo medido (RTO de la base): ver la tabla del #87.

## Crear y destruir todo: un comando cada uno (#72)

Los dos corren en la **laptop del orquestador** (PowerShell, raíz del repositorio). Requisitos,
variables y secretos: `README.md`. Las otras dos laptops solo necesitan estar encendidas, con la
sesión de Windows iniciada, Tailscale conectado y el repositorio en `main`.

```powershell
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\destruir-todo.ps1   # pide "DESTRUIR e03" y TS_API_KEY
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\crear-todo.ps1      # pide 4 secretos; az login a la mitad
```

| Fase de crear-todo | Qué hace | Si falla |
|---|---|---|
| revisar | secretos, llave de ctl01, SSH a loki y honeyclown, repos en `main`, que no existan las VMs | lo dice el mensaje; nada se creó |
| remotas | en paralelo: `lanzar-remoto.ps1` de Abdel (hv01, nas01, srv01, mail01) y de Fátima (dc01, mail01) | borrar solo la VM a medias en esa laptop (`destruir-vm.ps1 -Nombre <vm>`) y `-SoloRemotas -Solo abdel` (o `fatima`); luego `-Desde make` |
| ctl01 | `virtualbox\crear-vm.ps1 -Nombre hq-xal-ctl01` + llave + `ctl01/preparar-ctl01.sh` | borrar ctl01 (`virtualbox\destruir-vm.ps1`) y `-Desde ctl01` |
| azure | `az login --use-device-code --scope https://graph.microsoft.com//.default` en ctl01 si falta el token de ARM o el de Graph (Terraform necesita los dos) | `-Desde azure` |
| locales | mon01, ldap01, idp01 | borrar la VM a medias y `-Desde locales` |
| esperar | espera los trabajos remotos (avance en `%USERPROFILE%\raiz-crear\<fecha>\<laptop>.log`) | igual que remotas: borrar solo la VM a medias, `-SoloRemotas -Solo <laptop>` y luego `-Desde make` |
| make | en ctl01: `make crear ENTORNO=dev CREADOS=...` | dentro de ctl01: `make crear ENTORNO=dev DESDE=<fase>` |

Después de crear: contraseñas de las personas (paso 5b) y OTP de `ti` (paso 6): no son código.

Destruir: respaldo (llave de ctl01 + `~/raiz-crear`) → nube (`make destruir CONFIRMAR=si`) →
evidencia (`%USERPROFILE%\raiz-evidencia\<fecha>\`) → tailnet (`tailscale-borrar.sh` con las 10 VMs
locales) → remotas (`destruir-vm.ps1` en cada laptop) → locales (ctl01 al final). Si falla una
fase, `-Desde <fase>`; lo ya borrado no se repite.

Tiempos medidos (prueba completa del 2026-12-15): ver `%USERPROFILE%\raiz-crear\<fecha>\tiempos.csv`
y la tabla de RTO.

## Destruir (por partes)

**Explícalo al equipo y espera la confirmación antes de ejecutar cualquiera de estos comandos.**
- Nube: `make destruir` (Terraform pide confirmación; `CONFIRMAR=si` la omite). Con `TS_API_KEY`
  (`tskey-api-…`, caducidad corta) también quita `nube-app01` y `nube-db01` de la tailnet
  (`scripts/tailscale-borrar.sh`: solo nombres exactos con `tag:raiz`); si no, bórralos en la consola.
  Deja la evidencia (condición de aprobación 3) en `~/raiz-crear/<fecha>-destruir.log`.
  Se pierden los datos de PostgreSQL: al arrancar con la base vacía, el portal vuelve a cargar los
  lotes de demostración (`contenedores/portal/app/main.py`).
- VMs locales: `aprovisionamiento\virtualbox\destruir-vm.ps1 -Nombre <host>` (orquestador y
  Fátima) o `aprovisionamiento\vmware\destruir-vm.ps1 -Nombre <host>` (Abdel), y quitar la máquina
  de la tailnet (`scripts/tailscale-borrar.sh <host>` en ctl01 con `TS_API_KEY`, o la consola).
- **Reconstruir un solo host** (simulacro; contrato #83): VMs de Abdel con
  `aprovisionamiento\vmware\reconstruir-vm.ps1 -Nombre <host> -UsuariosGitHub <...>` (llave en
  `$env:TS_AUTHKEY`). Borra y recrea la VM, la deja en la tailnet y anota el RTO en
  `reconstrucciones.csv`. Después, desde ctl01: paso 3 (huellas) y `make probar LIMITE=<host>`.
- **Antes de borrar idp01:** los respaldos de Keycloak están en la misma VM
  (`/var/backups/keycloak`). Para conservar los OTP, copia el último fuera de la VM, a un lugar
  privado porque contiene secretos. Si no, las cuentas de `ti` vuelven a configurar su OTP.

## Pausar y reanudar (sin destruir)

| Qué | Apagar | Encender |
|---|---|---|
| Nube | `make nube-apagar` en ctl01 (deallocate: ahorra crédito) | `make nube-encender` en ctl01 (db01 y luego app01; espera el SSH) |
| Debian en VirtualBox (orquestador) | ACPI: `VBoxManage controlvm <vm> acpipowerbutton` | `VBoxManage startvm <vm> --type headless` |
| VMs de Abdel (VMware) | `vmrun stop <vm>.vmx soft` | `vmrun start <vm>.vmx gui` |
| Windows (Fátima) | Ignoran el ACPI: dentro de la VM, `shutdown /s /t 0` | VirtualBox, normal |

**Orden al apagar:** la nube y las de cada laptop en cualquier orden, salvo las Windows: primero
ben-cor-mail01 y luego ben-cor-dc01. ctl01 al final.

**Orden al encender:** ctl01; luego ldap01, idp01 y mon01; ben-cor-dc01 antes que ben-cor-mail01;
las de Abdel en cualquier orden; al final la nube. Después, `make ping ENTORNO=<dev|final>` (las
Windows tardan unos minutos; mon01 puede tardar ~3 min en aparecer en Tailscale).

**Botón de la nube (laptop del orquestador):** doble clic en `scripts\nube.cmd` muestra el estado
y ofrece encender o apagar. Sin preguntar: `powershell -ExecutionPolicy Bypass -File scripts\nube.ps1
-Accion encender|apagar|estado`. En ctl01: `make nube-estado`. Encender o apagar dos veces no hace
nada la segunda vez. Si `az` falla (red, sesión vencida), el botón lo dice y termina con error:
nunca lo reporta como "apagada".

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
| Una Windows sigue `offline` en Tailscale después de encender | Con poca RAM, el servicio Tailscale agota su tiempo de arranque y queda detenido | Dentro de la VM: `Start-Service Tailscale` |
| Una Windows se congela al reiniciar después de unirse al dominio | Reinicio de Windows en VirtualBox | `VBoxManage controlvm <vm> reset` y vuelve a correr el rol |
| `Service Unavailable` (503) en `https://hq-xal-mon01` | Varias recargas sin terminar el login juntan 7 cookies `state` y mod_auth_openidc rechaza la siguiente (`monitoreo-error.log`) | Ventana privada, borrar las cookies de `hq-xal-mon01` o esperar 5 min |
| El login se queda en un error de nombre con `sso.litoralcafe.mx` | En `dev` no está en DNS | Entrada en `hosts` de la máquina que prueba (paso 6) |
| hv01 (Proxmox) se queda sin red después de preparar la VM | Se instaló `ifupdown`, que desinstala `ifupdown2` | `preparar-vm-debian.sh` ya lo evita; nunca instales `ifupdown` a mano en Proxmox |
