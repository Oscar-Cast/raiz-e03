# Contrato: monitoreo (U1, Abdel)

Cómo queda vigilado un servicio de RAÍZ en `hq-xal-mon01` y qué necesita el monitoreo de los
demás. Sin secretos.

## Lo que se vigila solo (no hay que hacer nada)
- **Todo host del inventario** (`inventario/hosts.yml`): ping y banner SSH desde mon01. Si no
  responde a ninguno de los dos durante 2 minutos → alerta `HostCaido`.
- **Hosts Linux** con el rol `monitoreo_agente` (va en `site.yml` para el grupo `linux`):
  `node_exporter` en el puerto **9100/tcp**. Si un rol agrega un firewall, debe dejar abiertos
  el **22** y el **9100** para mon01.

## Cómo registra un servicio web su chequeo
1. Exponer un endpoint de salud por HTTP que responda **2xx** y, en el cuerpo, algo que confirme
   sus dependencias (p. ej. `{"estado":"ok","base_de_datos":"ok"}`).
2. Agregar un elemento a `mon_servicios_web` (en `configuracion/monitoreo/monitoreo/defaults/`
   o pedírselo a Abdel con un issue de contrato):
   ```yaml
   - nombre: portal-trazabilidad          # sin espacios
     host: nube-app01                     # nombre del inventario
     url: "http://{{ hostvars['nube-app01'].ansible_host }}/salud"
     cuerpo: '"base_de_datos": ?"ok"'     # expresión regular que debe aparecer
   ```
3. Si deja de responder 2xx o el cuerpo no coincide durante 2 minutos → alerta `ServicioWebCaido`.

| Servicio | Endpoint | Responsable |
|---|---|---|
| Portal de trazabilidad (U7) | `http://nube-app01/salud` | Oscar |

## Lo que el monitoreo necesita de otros servicios
| De quién | Qué | Estado |
|---|---|---|
| Correo (U3, Fátima) | Buzón o alias **`ti@litoralcafe.mx`** que acepte correo de `monitoreo@litoralcafe.mx` por SMTP 25 sin autenticación desde mon01 | Pendiente (acordado con el correo Linux de ben-coa-mail01) |
| IdP (U5, Fátima) | Cliente OIDC `monitoreo` para el login de Grafana (`vault_oidc_monitoreo_secret`) | Pendiente (#24/#42) |

Servidor de envío actual: `mon_smtp_servidor` = `ben-cor-mail01:25`. Cuando el correo Linux esté
integrado se puede cambiar a `ben-coa-mail01:25` en las variables del rol.

## Dónde ver el estado
- Prometheus: `http://hq-xal-mon01:9090` (consultas y objetivos, menú *Status → Targets*).
- Alertmanager: `http://hq-xal-mon01:9093` (alertas activas).
Solo se alcanzan desde la tailnet del equipo (ACL de Tailscale).
