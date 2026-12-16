# Guía de la defensa (35 min) — RAÍZ e03

Formato del enunciado (sección 8): **5 min** de arquitectura, **5 min** de estado, **15 min de
simulacro** (el profesor destruye un componente al azar) y **10 min de preguntas individuales**.
Regla del simulacro: se detecta **en el monitoreo** y se reconstruye **solo con el código y el
runbook**. Si se configura algo a mano, se dice en voz alta y se descuenta en automatización.

Todo se lanza desde **hq-xal-ctl01** (`ssh -p 2222 cosa@127.0.0.1` desde la laptop del orquestador):
```
cd ~/raiz-e03 && export PATH="$HOME/.local/bin:$PATH"
```
En `dev` (cada quien en su casa) se agrega `ENTORNO=dev` a todos los `make`.

---

## 1. Antes de empezar (5 min antes)

| Qué | Comando o lugar | Debe verse |
|---|---|---|
| Todas las VMs responden | `make ping ENTORNO=dev` | 12 `SUCCESS` |
| Monitoreo en verde | `https://hq-xal-mon01/targets` y `https://hq-xal-mon01/grafana/` (cuenta de `ti` + OTP) | Todo `up`; en *Alerts* solo `Watchdog`, que **siempre** está activa (es el latido que prueba que las alertas funcionan) |
| Servicios bien | `make verificar-servicios ENTORNO=dev` | `OK: monitoreo, NAS, hipervisor, AD, LDAP, IdP, correo y portal funcionan` |
| Portal público | `https://raiz-e03-trazabilidad.northcentralus.cloudapp.azure.com/salud` | `{"estado":"ok","base_de_datos":"ok"}` y candado válido (Let's Encrypt) |
| Cronómetro | Celular | Se inicia cuando el profesor dice "ya" |

---

## 2. Simulacro: lo que el profesor puede destruir y cómo se levanta

Pasos iguales para todo:
1. **Detectar:** en `https://hq-xal-mon01` → *Alerts* (o Grafana): `HostCaido` (VM o red, 2 min),
   `ServicioWebCaido` (portal, 2 min), `DnsCaido`, `RaidDegradado` (1 min), `AgenteCaido`. Las
   alertas también llegan por correo a `ti@litoralcafe.mx`.
2. **Reconstruir** con el comando de la tabla.
3. **Aplicar dos veces** el host (`make probar LIMITE=<host> ENTORNO=dev`): la 2.ª con `changed=0`.
4. **Verificar:** `make verificar-servicios ENTORNO=dev` y ver la alerta resolverse.

| Lo que destruye | Cómo se detecta | Cómo se levanta (sin pasos a mano) | RTO medido | Quién |
|---|---|---|---|---|
| **Contenedor del IdP** (`podman rm -f keycloak`, incluso con la imagen) | Sin sonda propia aún (contrato #107): el login de Prometheus/portal falla. Con el #107, `ServicioWebCaido` | **Solo**: systemd (`Restart=always`) lo relanza y podman vuelve a bajar la imagen. Confirmar con `make probar LIMITE=hq-xal-idp01` ×2 + verificar. Los datos están en `/opt/keycloak/data` (volumen), no se pierden | **1 min 48 s** en volver solo; **7 min 24 s** con 2 corridas + verificación (2026-12-11) | Oscar |
| **Despliegue del portal en la nube** (`docker compose down --rmi all` en nube-app01) | `ServicioWebCaido` (portal-trazabilidad) a los **2 min 38 s** | `make probar LIMITE=nube-app01 ENTORNO=dev` (reconstruye la imagen y levanta portal + Caddy) ×2 + verificar | **6 min 8 s** a portal en 200; **11 min 3 s** con verificación (2026-12-11) | Oscar |
| **Nube completa** (borran el grupo de recursos) | `HostCaido` de nube-app01 y nube-db01, `ServicioWebCaido` | `make crear ENTORNO=dev LIMITE=nube` (Terraform → Tailscale → aplicar ×2 → verificar). La base vuelve vacía y el portal recarga los lotes de demostración; para recuperar datos, restaurar el respaldo (runbook) | **≈ 12–15 min** (H2: nube 2 min 38 s + tailnet 1 min 7 s + aplicar e idempotencia de la nube) | Oscar |
| **Base de datos dañada** (borran la base `trazabilidad`) | `ServicioWebCaido` (`/salud` da `base_de_datos: error`) | Runbook → *Respaldo y restauración*: `make respaldo-probar` muestra que el respaldo sirve; restaurar con `pg_restore` (5 pasos del runbook) | **≈ 3 s** la restauración; **≈ 2 min** con los pasos | Oscar |
| **VM de Coatepec** (`ben-coa-srv01`, `-mail01` o `-nas01`) | `HostCaido` a los 2 min | En la laptop de Abdel: `reconstruir-vm.ps1 -Nombre <vm>` (#81). Luego, en ctl01: huella (`ssh-keygen -R <vm>`), `make probar LIMITE=<vm> ENTORNO=dev` ×2 + verificar. Si fue **mail01**: después aplicar **mon01** (`make probar LIMITE=hq-xal-mon01 ENTORNO=dev`), que copia el certificado nuevo del correo; si no, Alertmanager falla en STARTTLS y **no llegan las alertas por correo** | srv01 **6 min 46 s** · nas01 **6 min 53 s** · mail01 **7 min 18 s** (VM 4:37 + aplicar 2:41) | Abdel |
| **Un disco del RAID del NAS** | `RaidDegradado` (1 min) | Nada: el repuesto en caliente entra solo. Demostrarlo con `ansible-playbook pruebas/nas-falla-disco.yml` | Reconstrucción automática del RAID | Abdel |
| **Contenedor DNS `hq-xal-srv01`** (LXC en hv01) | `DnsCaido` (2 min) | `make probar LIMITE=hq-xal-hv01 ENTORNO=dev`: recrea el LXC, instala unbound y empuja la zona | **4 min 53 s** (detección 2:36 + reconstrucción 2:17) | Abdel |
| **mon01** (el monitoreo mismo) | No hay quien alerte: se nota porque `https://hq-xal-mon01` no abre. `Watchdog` deja de llegar | En la laptop del orquestador: `crear-vm.ps1 -Nombre hq-xal-mon01` → `make probar LIMITE=hq-xal-mon01` ×2 | Medido en la etapa 3 del #31 (VM ≈ 9 min + aplicar) | Oscar |
| **ldap01 o idp01 (VM completa)** | `HostCaido` | `crear-vm.ps1 -Nombre <vm>` en la laptop del orquestador → `make probar LIMITE=<vm>` ×2. **Después** aplicar a quien copia su CA: idp01 → portal y mon01; ldap01 → idp01 y ben-coa-mail01. Las contraseñas de las personas (paso 5b) y los OTP se vuelven a poner | ≈ 15–20 min (declarar las contraseñas como paso manual) | Oscar / Fátima |
| **ben-cor-dc01 o ben-cor-mail01** (Windows) | `HostCaido` | En la laptop de Fátima: `crear-vm.ps1` **desde el clon** de la imagen base (#96; va a la carpeta por omisión de VirtualBox). Desde ctl01, por SSH con `lanzar-remoto.ps1`. En ctl01: huella + `make probar LIMITE=<vm>` ×2. Si cae dc01, después aplicar ben-cor-mail01 (se une al dominio) | VM de prueba (`ben-hua-dc99`, perfil dc01) **2 min 50 s** lanzada por SSH; falta medir con el rol aplicado | Fátima |

**Si algo sale mal en el simulacro:** se dice en voz alta qué se hizo a mano, se anota como deuda
y se sigue. Es preferible a improvisar en silencio.

---

## 3. Entrar al correo después de reconstruir

No hay webmail: se entra con un cliente IMAP (Thunderbird, o el Correo de Windows).

| Buzón de | Servidor (entrante IMAP / saliente SMTP) | Usuario | Contraseña |
|---|---|---|---|
| Personas de Xalapa, Coatepec, Huatusco, itinerantes y temporales | **ben-coa-mail01**: IMAP **143 con STARTTLS**, SMTP **587 con STARTTLS** y autenticación normal | La dirección completa, p. ej. `rsolis@litoralcafe.mx` | La del LDAP (paso 5b del runbook) |
| Personas de Córdoba (`ou=cordoba`) | **ben-cor-mail01** (hMailServer): IMAP 143 / SMTP 587, STARTTLS | La dirección completa | La de AD (`LITORAL\<uid>`) |

- En `dev` el servidor se escribe con su nombre de Tailscale (`ben-coa-mail01`). En `lan`, con su IP
  de la ficha (10.10.17.11 / 10.10.49.11).
- El certificado es autofirmado de laboratorio (`mail.litoralcafe.mx`): el cliente pide aceptar
  una excepción. Es lo esperado; en `final` se cambia por uno emitido.
- Prueba sin cliente (desde ctl01): `openssl s_client -starttls imap -connect ben-coa-mail01:143`
  debe mostrar el certificado y `OK`.
- Prueba de punta a punta: `ansible-playbook pruebas/monitoreo-alerta.yml -e entorno=dev
  --vault-password-file .vault_pass -e victima=ben-coa-srv01` apaga una VM, espera `HostCaido` y
  comprueba que el correo llegó a `ti@`.
- SPF, DKIM y DMARC: un correo enviado por el 587 a `*@prueba.lab.litoralcafe.mx` queda en
  `/var/mail/receptor-lab` de ben-coa-mail01 con `dkim=pass`, `spf=pass` y `dmarc=pass`.

---

## 4. Preguntas probables (10 min individuales)

### Para todos
- **¿Qué es la idempotencia y cómo la demuestran?** Aplicar dos veces el mismo rol; la segunda
  vez `changed=0`. `make crear` lo comprueba solo (fase "idempotencia") y el video lo muestra.
- **¿Dónde están los secretos?** En `inventario/group_vars/all/vault.yml`, cifrado con Ansible
  Vault. La clave (`.vault_pass`) solo está en ctl01 y no se versiona. `make secretos` (gitleaks)
  revisa todo el historial: 0 hallazgos (`docs/evidencias/secretos.md`).
- **¿Qué pasa si se pierde ctl01?** El repositorio está en GitHub. `crear-todo.ps1` lo crea primero
  (`virtualbox\crear-vm.ps1 -Nombre hq-xal-ctl01`) y `ctl01/preparar-ctl01.sh` instala las herramientas,
  clona y pone `.vault_pass`. Entradas manuales: los secretos al empezar y `az login`.
- **¿Cuál es el punto de entrada único?** `aprovisionamiento\crear-todo.ps1` para crear las 12 VMs y la
  nube, y `aprovisionamiento\destruir-todo.ps1` para destruirlo todo, en la laptop del orquestador
  (README). Las otras laptops se manejan por SSH sobre Tailscale (`laptops.psd1`).
- **¿Por qué Tailscale?** Las VMs viven en tres laptops en tres casas. Sin abrir puertos, con ACL
  por etiqueta `tag:raiz` (ADR 0001, `docs/tailscale-acl.hujson`). En `lan` no se usa.
- **¿Qué se hizo con IA y cómo se verificó?** Ver `docs/declaracion-ia.md`. Nada entró sin PR, sin
  revisión de otra persona y sin correr dos veces con `changed=0`.

### Oscar (orquestador: aprovisionamiento, nube, portal, base común, Makefile)
- **¿Por qué Azure y esa región?** Azure for Students no pide tarjeta; la política solo permite
  5 regiones y `northcentralus` es la más cercana con el tamaño disponible (ADR 0002).
- **¿Cuánto cuesta la nube?** ≈ US$ 16.80/mes las dos VMs siempre encendidas, más ≈ US$ 3.6 de la
  IP pública y centavos del Blob. Se apagan con `make nube-apagar` (`docs/costos.md`).
- **¿Cómo se protege el portal público?** Solo 80/443 abiertos, y solo hacia app01 (NSG). HTTPS
  con Let's Encrypt (Caddy), HSTS, redirección 308. SSH y PostgreSQL no se ven desde internet;
  la administración va por Tailscale (ADR 0014).
- **¿Cómo se respalda la base sin llaves?** db01 tiene una identidad administrada con permiso
  solo sobre su contenedor de Blob; pide un token a IMDS. La cuenta no acepta llaves compartidas.
  Hay 7 días de borrado lógico y una regla que borra a los 30 días. La restauración se prueba con
  `make respaldo-probar` (ADR 0015).
- **¿Qué hace `make crear`?** nube (Terraform) → unir a Tailscale → esperar las VMs → aplicar
  → idempotencia → verificar. Guarda los tiempos en `~/raiz-crear/tiempos.csv`.
- **¿Qué es Terraform `plan` y por qué el estado no está en git?** `plan` muestra qué cambiaría
  sin tocar nada. El `tfstate` tiene IDs y a veces secretos: queda en ctl01 y está en `.gitignore`.
- **¿Por qué Watchdog está en rojo?** Es una alerta que siempre está activa a propósito. Si deja
  de llegar, se sabe que lo que falla es el monitoreo.

### Fátima (directorio LDAP, IdP Keycloak, Active Directory, correo Windows)
- **¿Por qué LDAP y además AD?** LDAP (OpenLDAP en ldap01) es el directorio central de las personas.
  AD en ben-cor-dc01 da el dominio que necesitan los equipos Windows de Córdoba (`ad.litoralcafe.mx`,
  NetBIOS `LITORAL`).
- **¿Cómo funciona el SSO?** Keycloak (realm `litoralcafe`) lee las personas del LDAP. Cada
  aplicación tiene su cliente OIDC (portal-trazabilidad, tienda, monitoreo, webmail). Las cuentas
  de `ti` tienen MFA (OTP) obligatorio (ADR 0006).
- **¿Qué pasa con una baja?** Se bloquea en el LDAP (`pwdAccountLockedTime`) y el rol cierra
  sus sesiones en Keycloak. No entra a nada ni recibe correo.
- **¿Y los temporales?** Prefijo `tmp-` y expiran a fin de febrero; el LDAP rechaza su bind al vencer.
- **¿Por qué hMailServer?** Ligero, gratuito y administrable por COM desde PowerShell. Buzones
  autenticados contra AD (ADR 0003).
- **¿Cómo crean las Windows desde código?** Imagen base con sysprep y clon enlazado (#96): de
  cerca de una hora desde el ISO a unos minutos.

### Abdel (almacenamiento, monitoreo, virtualización, pruebas)
- **¿Por qué RAID 5 con repuesto?** Tolera un disco caído y el repuesto entra solo; `RaidDegradado`
  avisa en 1 min. Respaldos versionados con rsnapshot y una prueba de restauración automática (ADR 0004).
- **¿Cómo se monitorea?** Prometheus con los objetivos generados del inventario: un host nuevo
  aparece solo. Blackbox hace ping, SSH, HTTP y DNS. Alertmanager manda los correos a `ti@`,
  Grafana muestra el tablero y el login es por el IdP (ADR 0008, 0010, 0013).
- **¿Por qué Proxmox y un LXC?** Hipervisor tipo 1 de HQ. El LXC `hq-xal-srv01` es el DNS interno
  (`int.litoralcafe.mx`, unbound) y cuenta como tercer servicio en contenedor (ADR 0005, 0012).
- **¿Cuántos usuarios aguanta?** Portal: 150 simultáneos sin pausa (≈ 2 000 navegando). NAS: 64.
  AD: ≥ 200 (`docs/pruebas-carga/`).
- **¿Cómo crean las VMs de VMware sin tocarlas?** ISO con preseed + `vmrun` (`crear-vm.ps1`,
  `reconstruir-vm.ps1`, #81).

---

## 5. Si el profesor pide ver algo concreto

| Pide | Mostrar |
|---|---|
| "Que no hay secretos" | `make secretos` → `0 hallazgos`; `docs/evidencias/secretos.md` |
| "La construcción desde cero" | El video (entregable 7) y `~/raiz-crear/tiempos.csv` |
| "La destrucción de la nube" | `~/raiz-crear/*-destruir.log`: termina en `¿existe el grupo …? false` |
| "Las decisiones" | `docs/adr/` (una por servicio, y las de capa) |
| "Qué hay desplegado" | `docs/as-built.md` y `docs/arquitectura.md` |
| "Los tiempos de recuperación" | Tabla de la sección 2 (y la del runbook) |
