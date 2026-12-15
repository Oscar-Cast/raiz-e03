# ADR 0018 — Capa de contenedores: qué se contenedoriza y qué no

- Estado: propuesto (Abdel revisa y firma; el orquestador lo redactó para el cierre)
- Fecha: 2026-12-11
- Autor: orquestador (zs24013043), con aportes de Abdel

## Contexto
El enunciado (sección 3, U6) pide que **al menos tres servicios corran en contenedores** y
explicar qué se contenedoriza y qué no.

## Decisión

| Servicio | Contenedor | Motivo |
|---|---|---|
| Keycloak (hq-xal-idp01) | **Podman** con unidad systemd, imagen fija `keycloak:26.8.2`, datos en volumen del host | La imagen oficial es la forma soportada; se actualiza cambiando una línea y vuelve sola si se borra (`Restart=always`; medido: 1 min 48 s) |
| Portal y tienda (nube-app01) | **Docker Compose**: imagen propia (`contenedores/portal`) + Caddy 2.11.9 | El código de la aplicación viaja como imagen; Caddy da HTTPS con Let's Encrypt sin tocar el host |
| Grafana (hq-xal-mon01) | **Podman**, imagen fija `grafana-oss:13.0.2` | Sin agregar repositorios externos al sistema (ADR 0013) |
| DNS interno (hq-xal-srv01) | **LXC** en Proxmox | Contenedor de sistema del hipervisor de HQ (ADR 0012) |

**No se contenedoriza:**
- **OpenLDAP, PostgreSQL, Postfix/Dovecot, Samba/RAID**: guardan datos o tocan discos y red del
  host (RAID, puertos 25/143/445). En la VM se administran y respaldan con las herramientas del
  sistema, y su falla se recupera reconstruyendo la VM con el código.
- **AD y hMailServer**: Windows Server; AD DS no corre en contenedores.
- **Prometheus/Alertmanager**: paquetes de Debian; mon01 tiene 1 GB y los paquetes evitan otra capa.

## Alternativas consideradas
- **Kubernetes (k3s)**: orquestación de sobra para cuatro contenedores y más RAM de la que hay en
  las laptops.
- **Docker en todas partes**: Podman no necesita demonio y se integra con systemd, lo que conviene
  en las VMs de HQ; en la nube Compose es lo más simple para dos servicios juntos.

## Consecuencias
- **Costo**: US$ 0 (software libre).
- Versiones fijas en el código; se actualiza con un PR.
- Simulacro: el contenedor del IdP vuelve solo; el portal se recupera con `make probar LIMITE=nube-app01`
  (6 min 8 s medido); el LXC, con `make probar LIMITE=hq-xal-hv01`.
