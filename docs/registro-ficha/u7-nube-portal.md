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
| Grupo de seguridad de red | `raiz-e03-nube-nsg` (por omisión + reglas del portal, abajo) | Entrada desde internet solo 443/80 a nube-app01; el resto por Tailscale |
| Recursos de VM | `raiz-e03-nube-app01`, `raiz-e03-nube-db01` (hostname `nube-app01`, `nube-db01`) | Ficha 6.6 (nombres) y 6.2 (hosts) |
| Tamaño de VM de nube | `Standard_B2ats_v2` | El único x86 económico disponible en la suscripción (ADR 0002) |
| IP pública del portal | `raiz-e03-nube-app01-pip` (Standard, estática), solo en `nube-app01` | URL pública con HTTPS (#73, ADR 0014) |
| Nombre público del portal | `raiz-e03-trazabilidad.northcentralus.cloudapp.azure.com` (etiqueta DNS de Azure) | No controlamos `litoralcafe.mx`; certificado de Let's Encrypt (#73) |
| Reglas de NSG del portal | `permitir-portal-https` (100, 443) y `permitir-portal-http` (110, 80), desde `Internet` solo a 10.20.1.10 | Reglas de red mínimas (#73); 80 solo para ACME y redirección |
| Proxy inverso | Caddy `2.11.9` en el Compose del portal, `/opt/portal/caddy/` | HTTPS y certificados (ADR 0014) |
| Cuenta de almacenamiento de respaldos | `raize03nuberesp` (StorageV2, LRS, privada, sin llaves compartidas), contenedor `trazabilidad` | Respaldo a almacenamiento de objetos (#74, ADR 0015); los nombres de cuenta no admiten guiones |
| Identidad administrada de db01 | `raiz-e03-nube-db01-id` (Storage Blob Data Contributor solo en el contenedor `trazabilidad`) | Sube los respaldos sin llaves ni contraseñas (#74) |
| Respaldo de la base | `/var/backups/trazabilidad` en nube-db01 (7 copias), timer `raiz-respaldo.timer` 01:30 diario, Blob 30 días | ADR 0015 |
| Copia del respaldo al NAS | `//ben-coa-nas01/respaldos-db` (nombre de Tailscale) en `inventario/host_vars/nube-db01.yml`; 4 intentos cada 30 s, no fatal; métricas `raiz_respaldo_nas_ultimo_exito_segundos` y `raiz_respaldo_nas_ok` | Segunda copia fuera de la nube (#101, #113, ADR 0015) |
