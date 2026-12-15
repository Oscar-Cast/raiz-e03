# Contrato: monitoreo (U1, Abdel)

Cómo queda vigilado un servicio de RAÍZ en `hq-xal-mon01` y qué necesita el monitoreo de los
demás. Sin secretos.

## Lo que se vigila solo (no hay que hacer nada)
- **Todo host del inventario** (`inventario/hosts.yml`): ping y banner SSH desde mon01. Si no
  responde a ninguno de los dos durante 2 minutos → alerta `HostCaido`.
- **Hosts Linux** con el rol `monitoreo_agente` (va en `site.yml` para el grupo `linux`):
  `node_exporter` en el puerto **9100/tcp**, que el mismo rol cierra para todos menos mon01
  (tabla nftables propia `inet raiz_monitoreo`). Si otro rol agrega un firewall, debe dejar
  abiertos el **22** y el **9100** para mon01, y **no** reiniciar `nftables.service` ni hacer
  `flush ruleset` (borraría esa tabla; el rol la vuelve a cargar en la siguiente corrida).

## Cómo publica un host una métrica propia (textfile)
`node_exporter` de Debian lee los archivos `*.prom` de `/var/lib/prometheus/node-exporter/` y los
publica con las métricas del host (sin configurar nada). Un servicio escribe ahí su archivo de
forma atómica (a un temporal en la misma carpeta y `mv`), con nombres que empiecen por `raiz_`.
Las alertas sobre esas métricas se piden a Abdel con un issue de contrato.

| Métrica | Host | Escribe | Alerta |
|---|---|---|---|
| `raiz_respaldo_ultimo_exito_segundos` (hora Unix del último respaldo bueno), `raiz_respaldo_bytes`, `raiz_respaldo_duracion_segundos` | nube-db01 | `raiz-respaldo.sh` (Oscar, #101) | `RespaldoTrazabilidadViejo` > 26 h; `RespaldoTrazabilidadAusente` si db01 lleva 2 h seguidas encendida y no la escribió |
| `raiz_respaldo_nas_ultimo_exito_segundos` (hora Unix de la última copia buena al NAS), `raiz_respaldo_nas_ok` (1/0 de la última corrida) | nube-db01 | `raiz-respaldo.sh` (Oscar, #116/#117) | `RespaldoNasViejo` > 26 h; `RespaldoNasFallo` si `raiz_respaldo_nas_ok == 0` por 10 min |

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
3. Si deja de responder 2xx o el cuerpo no coincide durante 1 min 30 s → alerta `ServicioWebCaido`
   (en el peor caso avisa a los ~2 min 30 s de la caída, por los sondeos cada 30 s).
   Con HTTPS, el certificado se valida siempre: si es autofirmado, el elemento lleva `ca` (ruta en
   mon01 de la CA) y, si la URL usa una dirección que no está en su SAN, `nombre_tls`. A menos de 14
   días de vencer → alerta `CertificadoPorVencer`.

| Servicio | Endpoint | Responsable |
|---|---|---|
| Portal de trazabilidad (U7) | `http://nube-app01/salud` | Oscar |
| Portal por su URL pública (U7, #73) | `https://<portal_fqdn_publico>/salud` (Let's Encrypt) | Oscar |
| IdP Keycloak (U5, #107) | `https://hq-xal-idp01/realms/litoralcafe/.well-known/openid-configuration` (cuerpo `"issuer"`, CA del IdP) | Fátima |

Los servidores DNS van en `mon_servicios_dns` (`nombre`, `host`, `servidor`, `consulta` y
`respuesta` esperada); si no responden o dan otra IP durante 2 minutos → alerta `DnsCaido`.

| Servicio | Servidor | Responsable |
|---|---|---|
| DNS interno `int.litoralcafe.mx` (U6, ADR 0012) | `hq-xal-hv01:53` en el laboratorio; `10.10.1.15` en `final` | Abdel |

## Lo que el monitoreo necesita de otros servicios
| De quién | Qué | Estado |
|---|---|---|
| Correo (U3, Fátima) | Cuenta de servicio **`monitoreo@litoralcafe.mx`** para enviar por el 587 con STARTTLS, y **`ti@litoralcafe.mx`** (grupo `ti` del LDAP) que reciba las alertas | Listo (#47, ver `docs/contratos/correo.md`) |
| IdP (U5, Fátima) | Cliente OIDC `monitoreo` (`vault_oidc_monitoreo_secret`) con callback `https://hq-xal-mon01.int.litoralcafe.mx/oauth2/callback` y, en el laboratorio, `https://hq-xal-mon01/oauth2/callback` (ADR 0010) | Pedido a Fátima: fijar el callback (hoy `/*`) y el origen de laboratorio |

Servidor de envío: `mail.litoralcafe.mx:587` (ben-coa-mail01; en `dev` se llega por Tailscale) con
STARTTLS obligatorio y la cuenta `monitoreo@` (`vault_correo_monitoreo_password`). El certificado
del correo se valida con el nombre `mail.litoralcafe.mx`.

## Dónde ver el estado
- Prometheus: `https://hq-xal-mon01/` en el laboratorio (`https://hq-xal-mon01.int.litoralcafe.mx/`
  en `final`): consultas, *Status → Targets* y la pestaña *Alerts*. Pide iniciar sesión en el IdP
  con una cuenta del grupo `ti` (con OTP). El firewall de mon01 solo abre el 443 a las subredes de
  gestión, a `hq-xal-ctl01` y a la tailnet del equipo; el 9090 solo escucha en localhost de mon01,
  así que los playbooks que consultan Prometheus deben correr la consulta en mon01
  (`http://127.0.0.1:9090`). El navegador necesita `sso.litoralcafe.mx` (y, en `lan`, también
  `hq-xal-mon01`) en su archivo `hosts`: tabla en el README del rol `monitoreo`.
- Alertmanager: solo escucha en localhost de mon01. Se abre con un túnel:
  `ssh -L 9093:127.0.0.1:9093 hq-xal-mon01` → `http://localhost:9093`.
