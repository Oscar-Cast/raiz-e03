# Registro de datos nuevos · U1 · Monitoreo

Dueño: Abdel. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Monitoreo en hq-xal-mon01 | Prometheus `:9090`, Alertmanager `:9093`, blackbox `:9115`; agente `node_exporter` `:9100/tcp` en todos los Linux | U1, ver ADR 0008 y `docs/contratos/monitoreo.md` |
| Correo de alertas | De `monitoreo@litoralcafe.mx` a `ti@litoralcafe.mx` por `mail.litoralcafe.mx:587` (ben-coa-mail01) con STARTTLS y autenticación; CA del correo en `/etc/prometheus/correo-ca.crt` de mon01 | U1: las alertas llegan al área de TI (reparto de correo del #47) |
