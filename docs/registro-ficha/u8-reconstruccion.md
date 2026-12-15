# Registro de datos nuevos · U8 · Reconstrucción

Dueño: orquestador. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Servicio y temporizador `raiz-tailscale-vigia` (rol `comun`) | Cada 2 min reinicia `tailscaled` si quedó en `NeedsLogin`/`NoState` con red disponible; archivo adicional `tailscaled.service.d/10-raiz-red.conf` (espera ≤ 90 s la ruta por omisión) | #120: ldap01 quedó 10 h fuera de la tailnet tras arrancar sin red |
