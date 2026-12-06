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
- **Superficie mínima** (revisión del PR #43): Alertmanager y blackbox escuchan solo en
  `127.0.0.1` y Alertmanager no abre su puerto de clúster, porque sin login cualquiera de la red
  podría crear silencios o usar blackbox para sondear URL arbitrarias. Prometheus (9090) y
  `node_exporter` (9100) se protegen con una **tabla nftables propia** (`inet raiz_monitoreo`):
  9100 solo desde mon01, 9090 solo desde gestión, ctl01 y la tailnet. Tabla propia en lugar de
  un firewall completo para no pisar reglas de otros roles, de Docker ni de Tailscale.
- **Vigilar al propio monitoreo**: `Watchdog` (siempre activa, sin correo), `MonitoreoDegradado`
  (`up` de Prometheus, Alertmanager y blackbox) y `SinSondeos` (`absent()` de los ping).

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
  `windows_exporter` y se aplique `monitoreo_agente` en la nube. La interfaz de Prometheus
  tiene inicio de sesión OIDC desde el ADR 0010 (Apache + mod_auth_openidc en el 443; Prometheus
  solo en localhost). Alertmanager solo se ve con un túnel SSH. El correo sale por el 587 de ben-coa-mail01
  con STARTTLS obligatorio y la cuenta `monitoreo@` (#27, #47). Si cae el propio Alertmanager nadie avisa por correo: falta un
  "dead man's switch" externo que reciba el `Watchdog`. Versiones sin fijar (`state: present`):
  aceptable con Debian stable, que solo publica correcciones.
- **Pendiente**: Grafana (el login OIDC del cliente `monitoreo` quedó resuelto sin Grafana, ADR 0010), `windows_exporter`, y en `lan`
  confirmar que hay ruta de 10.10.0.0/16 a 10.20.0.0/16 para sondear la nube (si no, esos dos
  hosts se sondean por su nombre de Tailscale).
