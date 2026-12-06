# Rol `monitoreo` (U1 · hq-xal-mon01)

Vigila todo RAÍZ desde `hq-xal-mon01` y avisa por correo. Atiende el incidente de U1 (la empresa
se entera de las fallas cuando alguien se queja). Decisión en
[ADR 0008](../../../docs/adr/0008-monitoreo-prometheus.md); cómo se registra un servicio en
[docs/contratos/monitoreo.md](../../../docs/contratos/monitoreo.md).

## Qué hace
1. Instala **Prometheus**, **Alertmanager** y **blackbox exporter** de Debian 13 (sin
   repositorios externos). Retención de 30 días con tope de 2 GB. Alertmanager y blackbox
   escuchan solo en `127.0.0.1` (Alertmanager sin puerto de clúster).
2. **Genera los objetivos desde el inventario** (`/etc/prometheus/objetivos/`):
   - `todos.yml`: los 12 hosts → ping (ICMP) y banner SSH, sin agente;
   - `linux.yml`: los hosts Linux → `node_exporter` en el 9100.
   Cada objetivo lleva las etiquetas `sitio`, `unidad`, `dueno` y `so` del inventario.
   Prometheus relee estos archivos solo: agregar un host al inventario y aplicar el rol basta.
3. Sondea los **endpoints de salud** de `mon_servicios_web` (hoy el portal de nube-app01).
4. **Reglas de alerta** (`/etc/prometheus/reglas/raiz.yml`, validadas con `promtool`):
   | Alerta | Cuándo | Severidad |
   |---|---|---|
   | `HostCaido` | ni ping ni SSH por 2 min | crítica |
   | `SSHCaido` | responde a ping pero no a SSH por 5 min | aviso |
   | `AgenteCaido` | `node_exporter` no responde por 5 min | aviso |
   | `DiscoCasiLleno` | menos del 15 % libre por 10 min | aviso |
   | `RaidDegradado` | un arreglo md perdió un disco (U4) | crítica |
   | `ServicioWebCaido` | el endpoint de salud no da 2xx o reporta una dependencia caída | crítica |
   | `MonitoreoDegradado` | Prometheus, Alertmanager o blackbox no responden por 2 min | crítica |
   | `SinSondeos` | no hay resultados de ping por 5 min (el monitoreo está ciego) | crítica |
   | `Watchdog` | siempre activa; prueba que la cadena funciona (no manda correo) | ninguna |
5. **Alertmanager** manda las alertas (y su resolución) a `ti@litoralcafe.mx` por el **587 de
   ben-coa-mail01** (`mail.litoralcafe.mx`) con **STARTTLS obligatorio** y la cuenta de servicio
   `monitoreo@litoralcafe.mx` del LDAP (validado con `amtool check-config`). El certificado del
   correo es autofirmado: el rol lo copia del servidor (`/etc/prometheus/correo-ca.crt`) y lo usa
   como CA, validando el nombre `mail.litoralcafe.mx`; nunca se desactiva la verificación.

El rol `monitoreo_agente` instala y activa `prometheus-node-exporter`; en `site.yml` corre para el
grupo `linux`, antes del play de monitoreo. También pone el **firewall de los puertos del
monitoreo** con una tabla nftables propia (`inet raiz_monitoreo`, en
`/etc/nftables.d/raiz-monitoreo.nft`) que solo filtra esos puertos y no toca otras reglas:
- en todos los Linux, el **9100** solo acepta conexiones de mon01 (su IP de la ficha y sus IP de
  Tailscale);
- en mon01, el **9090** solo acepta las subredes de gestión, `hq-xal-ctl01` y la tailnet
  (`mon_acceso_web`).

`nftables.service` queda habilitado para el arranque pero el rol nunca lo reinicia (su
`/etc/nftables.conf` hace `flush ruleset` y borraría las reglas de Docker o Tailscale); solo
recarga su propia tabla con `nft -f`.

## Variables principales
| Variable | Por omisión |
|---|---|
| `mon_retencion` / `mon_retencion_tamano` / `mon_intervalo` | `30d` / `2GB` / `30s` |
| `mon_acceso_web` (rol `monitoreo_agente`) | gestión de cada sitio, ctl01 y `100.64.0.0/10` |
| `mon_servicios_web` | portal-trazabilidad en `http://nube-app01/salud` |
| `mon_caido_tras` / `mon_disco_libre_min` | `2m` / `0.15` |
| `mon_alertas_para` / `mon_alertas_de` | `ti@litoralcafe.mx` / `monitoreo@litoralcafe.mx` |
| `mon_smtp_host` / `mon_smtp_servidor` | `ben-coa-mail01` / `<su ansible_host>:587` |
| `mon_smtp_usuario` / `mon_smtp_nombre_tls` | `monitoreo@litoralcafe.mx` / `mail.litoralcafe.mx` |

## Secretos
- `vault_correo_monitoreo_password`: contraseña de `monitoreo@` para el 587. Queda en
  `/etc/prometheus/alertmanager.yml` (0640 root:prometheus) y la plantilla no se muestra con `--diff`.
- El login OIDC usará `vault_oidc_monitoreo_secret` (#24).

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
- **Prometheus**: `http://hq-xal-mon01:9090`, solo desde gestión, ctl01 y la tailnet (firewall).
  No tiene login todavía (llega con Grafana + OIDC, #24); la pestaña *Alerts* muestra las alertas.
- **Alertmanager** solo escucha en localhost de mon01. Para verlo o crear un silencio:
  `ssh -L 9093:127.0.0.1:9093 hq-xal-mon01` y abrir `http://localhost:9093`.
