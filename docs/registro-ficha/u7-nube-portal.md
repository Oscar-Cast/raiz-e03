# Registro de datos nuevos · U7 · Nube y portal

Dueño: orquestador. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Base de datos del portal | PostgreSQL 17 en nube-db01: base `trazabilidad`, usuario `portal` (`vault_db_password`), solo `hostssl` desde el grupo `app` | Rol `trazabilidad_db` (U7) |
| Portal y tienda | Contenedor `raiz/portal:local` en nube-app01, puerto 80; rutas `/trazabilidad`, `/api/lotes/<código>`, `/tienda`, `/salud` | Rol `portal` (U7); solo por Tailscale (ADR 0002) |
| Códigos de lote | `LC-<SITIO>-<AAAA>-<nnn>` (p. ej. `LC-HUA-2026-001`) | Formato de los datos de demostración del portal |
| Proveedor de nube | Azure for Students, región `northcentralus` | Ficha 6.6 deja el proveedor libre (ver ADR 0002) |
| Grupo de recursos | `raiz-e03-nube-rg` | Contenedor de todos los recursos NUBE |
| Red virtual | `raiz-e03-nube-vnet` (10.20.0.0/16); subredes `raiz-e03-nube-snet-{app,datos,gestion}` | Ficha 6.3 |
| Grupo de seguridad de red | `raiz-e03-nube-nsg` (solo reglas por omisión) | Sin entrada desde internet; se administra por Tailscale |
| Recursos de VM | `raiz-e03-nube-app01`, `raiz-e03-nube-db01` (hostname `nube-app01`, `nube-db01`) | Ficha 6.6 (nombres) y 6.2 (hosts) |
| Tamaño de VM de nube | `Standard_B2ats_v2` | El único x86 económico disponible en la suscripción (ADR 0002) |
