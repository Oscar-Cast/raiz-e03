# Registro de datos nuevos · U8 · Reconstrucción

Dueño: orquestador. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Servicio y temporizador `raiz-tailscale-vigia` (rol `comun`) | Cada 2 min reinicia `tailscaled` si quedó en `NeedsLogin`/`NoState` con red disponible; archivo adicional `tailscaled.service.d/10-raiz-red.conf` (espera ≤ 90 s la ruta por omisión) | #120: ldap01 quedó 10 h fuera de la tailnet tras arrancar sin red |
| MTU de `tailscale0`: `comun_tailscale_mtu` (rol `comun`, archivo `tailscaled.service.d/20-raiz-mtu.conf`) | 1200 (Tailscale usa 1280) | #123: paquetes grandes perdidos en rutas directas desde ctl01; margen en datos móviles para la defensa |
| Entrada `sso.litoralcafe.mx` en `/etc/hosts` de hq-xal-ctl01 (rol `comun`) | IP con la que ctl01 llega a hq-xal-idp01 (Tailscale en dev, 10.10.1.13 en lan/final) | #127: `make verificar-servicios` prueba el SSO desde ctl01 (#121) |
