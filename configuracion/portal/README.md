# Portal de trazabilidad y tienda (U7) — dueño: orquestador

| Rol | Host | Qué hace |
|---|---|---|
| `trazabilidad_db/` | nube-db01 (10.20.2.10) | PostgreSQL 17 de Debian; base `trazabilidad`, usuario `portal` (`vault_db_password`); solo acepta conexiones `hostssl` desde los hosts del grupo `app` |
| `portal/` | nube-app01 (10.20.1.10) | Docker + Compose; construye `contenedores/portal/` y lo publica en el puerto 80 |

La app (`contenedores/portal/`, FastAPI) crea su esquema al arrancar y carga datos de
demostración si la base está vacía.

## Cómo se usa
Solo por la tailnet (ADR 0002: sin IP pública):

- `http://nube-app01/trazabilidad`: consulta de lotes para el importador.
- `http://nube-app01/api/lotes/LC-HUA-2026-001`: lo mismo en JSON.
- `http://nube-app01/tienda`: catálogo.
- `http://nube-app01/salud`: estado de la app y de la base (para el monitoreo, U1).

## Probar
```
make probar LIMITE=nube-db01    # dos veces: la segunda con changed=0
make probar LIMITE=nube-app01
curl -s http://nube-app01/salud
```

## Pendiente
- Login OIDC con los clientes `tienda` y `portal-trazabilidad` cuando exista el IdP (#24).
- Nombres `tienda.` y `trazabilidad.litoralcafe.mx`: no controlamos el dominio. En la tailnet se
  usa el nombre MagicDNS `nube-app01`.
