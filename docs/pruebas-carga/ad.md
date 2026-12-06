# Pruebas de carga: ad

Generado por `pruebas/carga-ad.yml` (no editar a mano). Método y umbrales en
[README.md](README.md) y en el [ADR 0009](../adr/0009-pruebas-de-carga.md).

- **Objetivo**: ben-cor-dc01 (ben-cor-dc01:389)
- **Operación**: búsqueda LDAP anónima del rootDSE (defaultNamingContext)
- **Criterio**: p95 ≤ 500.0 ms y errores ≤ 1.0 %

## Corridas

| Fecha | Origen | Entorno | Usuarios simultáneos que aguanta | op/s en ese punto | p95 (ms) | op/s máximo |
|---|---|---|---|---|---|---|
| 2026-12-05 19:42 | Loki | dev | ≥ 200 (sin llegar al límite) | 1054.2 | 219.9 | 1054.2 |
| 2026-12-05 19:45 | Loki | dev | ≥ 200 (sin llegar al límite) | 1029.9 | 235.3 | 1029.9 |

## Reproducibilidad (últimas dos corridas)

- Usuarios que aguanta: 200 y 200 → mismo orden de magnitud
- op/s máximo: 1054.2 y 1029.9 → mismo orden de magnitud
- Veredicto: **reproducible** (criterio del issue #28: el mismo orden de magnitud).

## Detalle de la última corrida (2026-12-05 19:45)

| Usuarios | Duración (s) | Operaciones | Errores | op/s | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---|---|---|---|---|---|---|
| 1 | 20.0 | 216 | 0 | 10.8 | 91.2 | 98.5 | 105.8 |
| 5 | 20.1 | 1078 | 0 | 53.7 | 90.9 | 99.4 | 107.6 |
| 10 | 20.1 | 2135 | 0 | 106.3 | 92.2 | 100.6 | 111.2 |
| 25 | 20.1 | 5292 | 0 | 263.3 | 93.1 | 101.1 | 110.6 |
| 50 | 20.1 | 10297 | 0 | 512.4 | 94.7 | 108.0 | 133.5 |
| 100 | 20.1 | 18749 | 0 | 932.7 | 100.4 | 132.9 | 175.1 |
| 200 | 20.1 | 20749 | 0 | 1029.9 | 173.1 | 235.3 | 445.1 |
