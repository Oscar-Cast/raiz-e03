# ADR 0008 — Monitoreo de RAÍZ: Prometheus con objetivos generados desde el inventario

- Estado: propuesto
- Fecha: 2026-11-30
- Autor: Abdel

## Contexto
U1: la empresa se entera de una falla "cuando alguien llama a quejarse" (ficha, sección 5). El
issue #27 pide monitorear en `hq-xal-mon01` **todos** los hosts del inventario (Linux, Windows y
nube) sin darlos de alta a mano, mandar alertas por correo y, más adelante, entrar con OIDC
(cliente `monitoreo`). mon01 es pequeña (1 vCPU, 1 GB de RAM) y las VMs están repartidas en tres
laptops unidas por Tailscale.

## Decisión
**Prometheus + Alertmanager + blackbox exporter**, de los repositorios de Debian 13:
- **Sin agente para todos los hosts**: blackbox hace ping y lee el banner de SSH. Así entran las
  Windows y la nube sin instalarles nada. Un host está "caído" solo si no responde **ni** a ping
  **ni** a SSH, para que un firewall que bloquea ICMP no dé falsas alarmas.
- **Agente `node_exporter` solo en Linux** (rol `monitoreo_agente`): disco, memoria y estado del
  RAID por `mdadm` (alerta `RaidDegradado`, ligada a U4).
- **Objetivos generados desde el inventario**: el rol escribe `/etc/prometheus/objetivos/*.yml`
  con `groups['all']` y Prometheus los relee solo (`file_sd`). Agregar un host al inventario y
  aplicar el rol basta; nadie edita listas a mano. Cada métrica lleva `sitio`, `unidad`, `dueno`
  y `so` del inventario.
- **Servicios web por su endpoint de salud** (`mon_servicios_web`): hoy el portal
  (`http://nube-app01/salud`, que además confirma la base de datos).
- **Alertas por correo** con Alertmanager al buzón `ti@litoralcafe.mx`.

## Alternativas consideradas
- **Zabbix**: muy completo y con agente para Windows, pero necesita base de datos y servidor web;
  no cabe bien en 1 GB de RAM y su configuración vive en la base, no en el repositorio.
- **Nagios/Icinga**: el modelo clásico, pero cada host y servicio se declara a mano o con
  plantillas propias; generar todo desde el inventario es más trabajo que con `file_sd`.
- **SNMP** (la unidad se llama "Monitoreo y SNMP"): útil para equipos de red, que el laboratorio
  no tiene. Queda como siguiente paso con `snmp_exporter` cuando haya switches o impresoras.
- **Grafana desde ya**: no viene en Debian main y el login debe ser OIDC (#24, todavía en
  revisión). Se agrega cuando el IdP esté integrado; mientras tanto se usa la interfaz de
  Prometheus y de Alertmanager.

## Consecuencias
- **Costo**: $0; todo es software libre empaquetado en Debian. ~150 MB de RAM en mon01.
- **Quién más lo entiende**: Prometheus es el estándar actual; las reglas están en un solo archivo
  (`reglas.yml.j2`) y en español.
- **Qué le decimos al auditor**: los 12 hosts aparecen sin alta manual (prueba
  `pruebas/monitoreo-alerta.yml`) y al apagar uno se dispara `HostCaido`.
- **Limitaciones**: Windows y nube solo tienen sondeos sin agente hasta que se instale
  `windows_exporter` y se aplique `monitoreo_agente` en la nube. Las interfaces de Prometheus
  (9090) y Alertmanager (9093) no tienen login: solo las alcanzan el equipo y las VMs por la ACL
  de Tailscale. El correo sale sin TLS mientras el servidor de correo no tenga certificado.
- **Pendiente**: Grafana con OIDC (cliente `monitoreo`, #24) y `windows_exporter`.
