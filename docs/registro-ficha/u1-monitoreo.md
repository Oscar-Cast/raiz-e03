# Registro de datos nuevos · U1 · Monitoreo

Dueño: Abdel. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Monitoreo en hq-xal-mon01 | Prometheus `:9090`, Alertmanager `:9093`, blackbox `:9115` (los tres solo en localhost); agente `node_exporter` `:9100/tcp` en todos los Linux | U1, ver ADR 0008 y `docs/contratos/monitoreo.md` |
| Login del monitoreo | Apache + mod_auth_openidc en `:443/tcp` de hq-xal-mon01; URL `https://hq-xal-mon01.int.litoralcafe.mx` (laboratorio: `https://hq-xal-mon01`); callback OIDC `/oauth2/callback`; solo grupo `ti`; certificado autofirmado en `/etc/ssl/monitoreo/` | U1: Prometheus con inicio de sesión (ADR 0010, #27) |
| Correo de alertas | De `monitoreo@litoralcafe.mx` a `ti@litoralcafe.mx` por `mail.litoralcafe.mx:587` (ben-coa-mail01) con STARTTLS y autenticación; CA del correo en `/etc/prometheus/correo-ca.crt` de mon01 | U1: las alertas llegan al área de TI (reparto de correo del #47) |
| Tablero del monitoreo | Grafana OSS 13.0.2 en Podman (`grafana.service`) en hq-xal-mon01, solo en `127.0.0.1:3000`; se entra por Apache en `https://hq-xal-mon01.int.litoralcafe.mx/grafana/` (laboratorio: `https://hq-xal-mon01/grafana/`) con el mismo login (`auth.proxy`); tablero `raiz-estado`; archivos en `/etc/raiz-grafana/` y datos en `/var/lib/raiz-grafana/`; cuenta local `raiz-grafana-local` | U1: tablero con todos los hosts por sede (ADR 0013, #94) |
| Alertas del respaldo de la base | `RespaldoTrazabilidadViejo` (último respaldo bueno > `mon_respaldo_max_horas` = 26 h, por 10 min) y `RespaldoTrazabilidadAusente` (nube-db01 encendida 2 h seguidas, `mon_respaldo_ausente_tras`, sin ningún respaldo), severidad aviso; métrica `raiz_respaldo_ultimo_exito_segundos` del textfile de node_exporter de nube-db01; panel "Último respaldo de la base" en `raiz-estado`; prueba `pruebas/alerta-respaldo-db.yml` | U4/U7: saber si el respaldo de la base dejó de salir (#101) |
| Alertas de la copia del respaldo al NAS | `RespaldoNasViejo` (última copia buena al NAS > `mon_respaldo_max_horas` = 26 h, por 10 min) y `RespaldoNasFallo` (`raiz_respaldo_nas_ok == 0` por 10 min), severidad aviso; métricas `raiz_respaldo_nas_*` del textfile de node_exporter de nube-db01 | La copia al NAS no es fatal para el respaldo (#117, PR #116) |
