# Rol `correo_windows` (U3 · ben-cor-mail01)

Correo de **`litoralcafe.mx`** con **hMailServer 5.7.2** (ver ADR 0003). Responde al incidente
de U3: la factura a un cliente europeo llega a spam porque sale de un dominio personal.

## Qué hace
1. Une la VM a `ad.litoralcafe.mx` (solo IPv4 y DNS al DC en todos los adaptadores menos Tailscale: un hotspot anuncia su DNS por IPv6 y le gana al DC; el de la ficha se busca por su IP, no por su nombre; Tailscale no toma el
   DNS; SSH y ping en todos los perfiles de firewall). Tailscale arranca con retraso y los servicios
   tienen 3 min para arrancar (`correo_servicios_espera_ms`): con poca RAM quedaba detenido al encender.
   Ese tiempo vale para todos los servicios y se fija en todos los entornos, aunque no haya Tailscale.
2. Descarga el instalador oficial (SHA-256 fijado) y lo instala sin interfaz y **sin `/LOG`**: el
   log de Inno Setup guardaría la contraseña de administración. Si existe, lo borra.
3. Firewall: 25, 587 y 143 solo desde `correo_redes_permitidas` (10.10.0.0/16 y Tailscale).
4. Llaves privadas (DKIM y TLS, del vault) en `C:\ProgramData\hMailServer\privado`, **sin herencia
   de permisos**: SYSTEM y Administradores con control total y `NT SERVICE\hMailServer` (la cuenta
   del servicio) solo lectura. Nadie más las lee.
5. Configura por la API COM (`files/configurar-hmailserver.ps1`, idempotente y respeta `--check`):
   - nombre SMTP `mail.litoralcafe.mx`; **POP3 apagado** y su puerto borrado;
   - **TLS** con el certificado de laboratorio `files/mail.litoralcafe.mx.crt` (llave en el vault):
     25 con STARTTLS opcional (entre servidores), **587 y 143 con STARTTLS obligatorio**;
   - **rangos de seguridad** declarados: nadie hace relay de externo a externo, autenticarse exige
     TLS, y desde fuera de la red interna nadie envía como `@litoralcafe.mx` sin autenticarse. En `dev`, la
     IP de Tailscale de ben-coa-mail01 se resuelve al aplicar: si esa VM se recrea, vuelve a aplicar el rol.
     Borra antes su equipo viejo en la consola de Tailscale: si sigue ahí, el nombre resuelve a la IP
     vieja, la corrida pasa y ben-coa-mail01 no entra en su rango;
   - dominio `litoralcafe.mx` con firma **DKIM** (selector `raiz2026`, RSA SHA-256, relaxed/relaxed);
   - buzones de `correo_buzones` **autenticados contra AD** (`LITORAL\<uid>`): si la cuenta se
     deshabilita en AD, el buzón deja de aceptar inicio de sesión;
   - **solo buzones de Córdoba** (reparto por sitio, ADR 0003): `ti@`, `postmaster@`, `dmarc@`,
     `abuse@` y `monitoreo@` viven en el correo Linux; `correo_retirar` los quita de aquí si existían;
   - relay de salida opcional (`correo_relay_*`; para enviar una contraseña rotada,
     `correo_relay_rotar: true`).
6. Opcional (`correo_dns_en_dc: true`, solo laboratorio): crea la zona `litoralcafe.mx` en el DC con
   A, MX, SPF, DKIM y DMARC. **Ojo:** esa zona tapa `sso.`, `tienda.`, `trazabilidad.`, etc. para
   quien use el DNS del DC; por eso viene apagada.

## Registros DNS públicos que hay que publicar
| Nombre | Tipo | Valor |
|---|---|---|
| `litoralcafe.mx` | MX | `mail.litoralcafe.mx` → ben-coa-mail01 (MX único, ADR 0003) |
| `mail.litoralcafe.mx` | A | IP pública del servidor de correo |
| `litoralcafe.mx` | TXT | `v=spf1 mx ip4:10.10.49.11 -all` (el MX y este servidor) |
| `raiz2026._domainkey.litoralcafe.mx` | TXT | `v=DKIM1; k=rsa; p=<llave pública>` |
| `_dmarc.litoralcafe.mx` | TXT | `v=DMARC1; p=quarantine; rua=mailto:dmarc@litoralcafe.mx` |

La llave pública sale de la privada del vault:
`openssl rsa -pubout | grep -v '^-----' | tr -d '\n'`.

## Secretos (vault)
| Variable | Uso |
|---|---|
| `vault_correo_hmail_admin_password` | Administración de hMailServer |
| `vault_correo_dkim_privada` | Llave privada RSA 2048 de DKIM (PEM) |
| `vault_correo_tls_clave` | Llave privada del certificado TLS de laboratorio |
| `vault_ad_admin_password` | Unir la VM al dominio |
| `vault_correo_relay_password` | Solo si se usa relay |

## Probar
```
make lint
make probar LIMITE=ben-cor-mail01   # dos veces; la segunda con changed=0
openssl s_client -starttls smtp -connect ben-cor-mail01:587 -CAfile files/mail.litoralcafe.mx.crt
```
Requiere que `active_directory` ya se haya aplicado en ben-cor-dc01.
