# Rol `monitoreo` (U1 · hq-xal-mon01)

Vigila todo RAÍZ desde `hq-xal-mon01` y avisa por correo. Atiende el incidente de U1 (la empresa
se entera de las fallas cuando alguien se queja). Decisión en
[ADR 0008](../../../docs/adr/0008-monitoreo-prometheus.md); cómo se registra un servicio en
[docs/contratos/monitoreo.md](../../../docs/contratos/monitoreo.md).

## Qué hace
1. Instala **Prometheus**, **Alertmanager** y **blackbox exporter** de Debian 13 (sin
   repositorios externos). Retención de 30 días con tope de 2 GB. Prometheus, Alertmanager y
   blackbox escuchan solo en `127.0.0.1` (Alertmanager sin puerto de clúster).
2. **Genera los objetivos desde el inventario** (`/etc/prometheus/objetivos/`):
   - `todos.yml`: los 12 hosts → ping (ICMP) y banner SSH, sin agente;
   - `linux.yml`: los hosts Linux → `node_exporter` en el 9100.
   Cada objetivo lleva las etiquetas `sitio`, `unidad`, `dueno` y `so` del inventario.
   Prometheus relee estos archivos solo: agregar un host al inventario y aplicar el rol basta.
3. Sondea los **endpoints de salud** de `mon_servicios_web` (hoy el portal de nube-app01 por Tailscale y por su URL pública HTTPS, y
   Keycloak en hq-xal-idp01 por su documento de descubrimiento OIDC) y los
   **servidores DNS** de `mon_servicios_dns` (hoy el DNS interno del contenedor hq-xal-srv01,
   ADR 0012): pregunta por `hq-xal-mon01.int.litoralcafe.mx` y exige la IP del inventario.
4. **Reglas de alerta** (`/etc/prometheus/reglas/raiz.yml`, validadas con `promtool`):
   | Alerta | Cuándo | Severidad |
   |---|---|---|
   | `HostCaido` | ni ping ni SSH por 2 min | crítica |
   | `SSHCaido` | responde a ping pero no a SSH por 5 min | aviso |
   | `AgenteCaido` | `node_exporter` no responde por 5 min | aviso |
   | `DiscoCasiLleno` | menos del 15 % libre por 10 min | aviso |
   | `RaidDegradado` | un arreglo md perdió un disco (U4) | crítica |
   | `ServicioWebCaido` | el endpoint de salud no da 2xx o reporta una dependencia caída por 1 min 30 s | crítica |
   | `CertificadoPorVencer` | a un servicio web con HTTPS le quedan menos de 14 días de certificado por 1 h | aviso |
   | `DnsCaido` | el DNS interno no responde o no da la IP del inventario por 2 min (U6) | crítica |
   | `RespaldoTrazabilidadViejo` | el último respaldo bueno de la base (nube-db01) tiene más de 26 h, por 10 min. Con la nube apagada no hay métrica y no salta (#101) | aviso |
   | `RespaldoTrazabilidadAusente` | nube-db01 lleva 2 h seguidas encendida (su agente responde) y no hay ningún respaldo (#101) | aviso |
   | `RespaldoNasViejo` | la última copia buena del respaldo al NAS (`//ben-coa-nas01/respaldos-db`) tiene más de 26 h, por 10 min (#117) | aviso |
   | `RespaldoNasFallo` | la última corrida no pudo copiar el respaldo al NAS, por 10 min (#117). Dura hasta la siguiente copia buena (~24 h, el respaldo es diario); si además salta `RespaldoNasViejo`, Alertmanager la silencia (`inhibit_rules`: un correo por una sola causa). **Al apagar la nube llega un correo de "resuelta"** aunque nada se arregló: la serie queda obsoleta; al encenderla vuelve a saltar si la copia sigue fallando | aviso |
   | `MonitoreoDegradado` | Prometheus, Alertmanager o blackbox no responden por 2 min | crítica |
   | `SinSondeos` | no hay resultados de ping por 5 min (el monitoreo está ciego) | crítica |
   | `Watchdog` | siempre activa; prueba que la cadena funciona (no manda correo) | ninguna |
5. **Alertmanager** manda las alertas (y su resolución) a `ti@litoralcafe.mx` por el **587 de
   ben-coa-mail01** (`mail.litoralcafe.mx`) con **STARTTLS obligatorio** y la cuenta de servicio
   `monitoreo@litoralcafe.mx` del LDAP (validado con `amtool check-config`). El certificado del
   correo es autofirmado: el rol lo copia del servidor (`/etc/prometheus/correo-ca.crt`) y lo usa
   como CA, validando el nombre `mail.litoralcafe.mx`; nunca se desactiva la verificación.
6. **Inicio de sesión** ([ADR 0010](../../../docs/adr/0010-login-monitoreo.md), `tasks/login.yml`):
   **Apache** sirve HTTPS en el **443** y, con **mod_auth_openidc** (los dos de Debian main), solo
   deja pasar a Prometheus a quien inicie sesión en el IdP con el cliente OIDC **`monitoreo`** y
   sea del grupo **`ti`** (el IdP le pide el OTP). Authorization Code con PKCE S256; callback
   `<url>/oauth2/callback`. El certificado del IdP es autofirmado: el rol lo copia de
   hq-xal-idp01 (`/etc/apache2/idp-ca.crt`) y lo usa como CA, y fija `sso.litoralcafe.mx` en
   `/etc/hosts` a la dirección con la que mon01 llega a idp01. **Bajas:** el token se renueva
   cada minuto; si el IdP lo rechaza (baja, temporal vencida o sesión cerrada), Apache descarta
   la sesión y vuelve a pedir el inicio de sesión. La sesión dura como máximo 8 h y se cae tras
   30 min sin uso. Al final el rol comprueba que, sin sesión, el 443 manda al IdP con PKCE S256.
7. **Tablero Grafana** ([ADR 0013](../../../docs/adr/0013-tablero-grafana-contenedor.md),
   `tasks/grafana.yml`): Grafana OSS con versión fija en **Podman** (`grafana.service`, tope de
   300 MB), solo en `127.0.0.1:3000`. Se entra por Apache en **`/grafana/`** con el mismo inicio de
   sesión: Apache pasa el usuario en `X-WEBAUTH-USER` y Grafana lo acepta (`auth.proxy`) solo desde
   localhost; los usuarios entran como `Viewer`. La fuente de datos y el tablero `raiz-estado`
   (`files/raiz-estado.json`) se provisionan de solo lectura: estado de cada host por sede, salud de
   los servicios, alertas activas y CPU/RAM/disco de los Linux. La clave de la cuenta local
   `raiz-grafana-local` se genera una vez en mon01 (`/etc/raiz-grafana/admin.clave`, 0400).

El rol `monitoreo_agente` instala y activa `prometheus-node-exporter`; en `site.yml` corre para el
grupo `linux`, antes del play de monitoreo. También pone el **firewall de los puertos del
monitoreo** con una tabla nftables propia (`inet raiz_monitoreo`, en
`/etc/nftables.d/raiz-monitoreo.nft`) que solo filtra esos puertos y no toca otras reglas:
- en todos los Linux, el **9100** solo acepta conexiones de mon01 (su IP de la ficha y sus IP de
  Tailscale);
- en mon01, el **443** solo acepta las subredes de gestión, `hq-xal-ctl01` y la tailnet
  (`mon_acceso_web`); además hay que iniciar sesión.

`nftables.service` queda habilitado para el arranque pero el rol nunca lo reinicia (su
`/etc/nftables.conf` hace `flush ruleset` y borraría las reglas de Docker o Tailscale); solo
recarga su propia tabla con `nft -f`.

## Variables principales
| Variable | Por omisión |
|---|---|
| `mon_retencion` / `mon_retencion_tamano` / `mon_intervalo` | `30d` / `2GB` / `30s` |
| `mon_acceso_web` (rol `monitoreo_agente`) | gestión de cada sitio, ctl01 y `100.64.0.0/10` |
| `mon_servicios_web` | portal-trazabilidad (`http://nube-app01/salud`), portal-publico (`https://<portal_fqdn_publico>/salud`, solo si hay nombre público) e idp-keycloak (`https://hq-xal-idp01/realms/litoralcafe/.well-known/openid-configuration`, con la CA del IdP) |
| `mon_servicios_dns` | dns-interno: `hq-xal-hv01:53` en el laboratorio (hv01 lo reenvía al contenedor), `10.10.1.15` en `final` |
| `mon_caido_tras` / `mon_web_caido_tras` / `mon_disco_libre_min` / `mon_cert_aviso_dias` | `2m` / `1m30s` / `0.15` / `14` |
| `mon_alertas_para` / `mon_alertas_de` | `ti@litoralcafe.mx` / `monitoreo@litoralcafe.mx` |
| `mon_smtp_host` / `mon_smtp_servidor` | `ben-coa-mail01` / `<su ansible_host>:587` |
| `mon_smtp_usuario` / `mon_smtp_nombre_tls` | `monitoreo@litoralcafe.mx` / `mail.litoralcafe.mx` |
| `mon_web_url` | `https://hq-xal-mon01.int.litoralcafe.mx` en `final`; `https://hq-xal-mon01` en el laboratorio |
| `mon_oidc_cliente` / `mon_oidc_callback` / `mon_oidc_grupo` | `monitoreo` / `/oauth2/callback` / `ti` |
| `mon_oidc_renovar_s` / `mon_sesion_inactiva_s` / `mon_sesion_max_s` | `240` / `1800` / `28800` |
| `mon_grafana_imagen` / `mon_grafana_ruta` / `mon_grafana_memoria` | `docker.io/grafana/grafana-oss:13.0.2` / `/grafana` / `300m` |

## Secretos
- `vault_correo_monitoreo_password`: contraseña de `monitoreo@` para el 587. Queda en
  `/etc/prometheus/alertmanager.yml` (0640 root:prometheus) y la plantilla no se muestra con `--diff`.
- `vault_oidc_monitoreo_secret`: secreto del cliente OIDC `monitoreo`. Queda en
  `/etc/apache2/sites-available/monitoreo.conf` (0600 root) y la plantilla no se muestra con `--diff`.
- La clave que cifra la cookie de sesión se genera una vez en mon01 (`/etc/apache2/oidc.clave`, 0600)
  y no está en el repositorio.

## Probar
```
make lint
make probar LIMITE=hq-xal-mon01                 # dos veces; la segunda con changed=0
ansible-playbook pruebas/monitoreo-alerta.yml -e victima=ben-coa-srv01
#   fase 1: los 12 hosts del inventario aparecen solos
#   fase 2: apaga la VM víctima → llega HostCaido
#   fase 3: enciéndela → la alerta se resuelve
```
(Agrega `-e entorno=dev --vault-password-file .vault_pass` si trabajas por Tailscale.)

## Dónde ver el estado
- **Tablero (Grafana)**: `https://hq-xal-mon01/grafana/` en el laboratorio
  (`https://hq-xal-mon01.int.litoralcafe.mx/grafana/` en `final`), con la misma cuenta y los mismos
  requisitos de acceso que Prometheus (abajo). Es la vista para la defensa y el video.
- **Prometheus**: `https://hq-xal-mon01/` en el laboratorio (`https://hq-xal-mon01.int.litoralcafe.mx/`
  en `final`), solo desde gestión, ctl01 y la tailnet, con una cuenta del grupo `ti`. La pestaña
  *Alerts* muestra las alertas. Para cerrar la sesión:
  `https://hq-xal-mon01/oauth2/callback?logout=https%3A%2F%2Fhq-xal-mon01%2F`.
  Desde el navegador hay que agregar al archivo `hosts` de la laptop (y aceptar los certificados
  autofirmados de idp01 y de mon01):
  | Entorno | Entradas en `hosts` |
  |---|---|
  | `dev` (Tailscale) | `<IP de Tailscale de hq-xal-idp01>  sso.litoralcafe.mx` (`hq-xal-mon01` lo resuelve MagicDNS) |
  | `lan` (sin MagicDNS) | `10.10.1.11  hq-xal-mon01` y `10.10.1.13  sso.litoralcafe.mx` |
  | `final` | `10.10.1.11  hq-xal-mon01.int.litoralcafe.mx` y `10.10.1.13  sso.litoralcafe.mx`, mientras no estén en el DNS interno |
- Las consultas desde Ansible (pruebas) se hacen en mon01 contra `http://127.0.0.1:9090`.
- **Alertmanager** solo escucha en localhost de mon01. Para verlo o crear un silencio:
  `ssh -L 9093:127.0.0.1:9093 hq-xal-mon01` y abrir `http://localhost:9093`.
