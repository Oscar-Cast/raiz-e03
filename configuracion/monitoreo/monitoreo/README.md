# Rol `monitoreo` (U1 · hq-xal-mon01)

Vigila todo RAÍZ desde `hq-xal-mon01` y avisa por correo. Atiende el incidente de U1 (la empresa
se entera de las fallas cuando alguien se queja). Decisión en
[ADR 0008](../../../docs/adr/0008-monitoreo-prometheus.md); cómo se registra un servicio en
[docs/contratos/monitoreo.md](../../../docs/contratos/monitoreo.md).

## Qué hace
1. Instala **Prometheus**, **Alertmanager** y **blackbox exporter** de Debian 13 (sin
   repositorios externos). Retención de 30 días.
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
5. **Alertmanager** manda las alertas (y su resolución) a `ti@litoralcafe.mx` por SMTP
   (validado con `amtool check-config`).

El rol `monitoreo_agente` instala y activa `prometheus-node-exporter`; en `site.yml` corre para el
grupo `linux`, antes del play de monitoreo.

## Variables principales
| Variable | Por omisión |
|---|---|
| `mon_retencion` / `mon_intervalo` | `30d` / `30s` |
| `mon_servicios_web` | portal-trazabilidad en `http://nube-app01/salud` |
| `mon_caido_tras` / `mon_disco_libre_min` | `2m` / `0.15` |
| `mon_alertas_para` / `mon_alertas_de` | `ti@litoralcafe.mx` / `monitoreo@litoralcafe.mx` |
| `mon_smtp_servidor` / `mon_smtp_tls` | `ben-cor-mail01:25` / `false` |

## Secretos
Ninguno por ahora. El login OIDC de Grafana usará `vault_oidc_monitoreo_secret` (#24).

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
Prometheus en `http://hq-xal-mon01:9090` y Alertmanager en `http://hq-xal-mon01:9093`, solo desde
la tailnet del equipo.
