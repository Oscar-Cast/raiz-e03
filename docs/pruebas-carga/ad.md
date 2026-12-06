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
| 2026-12-05 22:09 | Loki | dev | ≥ 200 (sin llegar al límite) | 720.7 | 349.1 | 720.7 |
| 2026-12-05 22:13 | Loki | dev | ≥ 200 (sin llegar al límite) | 731.3 | 339.3 | 731.3 |

## Reproducibilidad (últimas dos corridas)

- Usuarios que aguanta: 200 y 200 → mismo orden de magnitud
- op/s máximo: 720.7 y 731.3 → mismo orden de magnitud
- Veredicto: **reproducible** (criterio del issue #28: el mismo orden de magnitud).

## Detalle de la última corrida (2026-12-05 22:13)

Las latencias son solo de las operaciones exitosas; los errores se cuentan aparte.

| Usuarios | Duración (s) | Operaciones | Errores | op/s | p50 (ms) | p95 (ms) | p99 (ms) | CPU del generador (núcleos) |
|---|---|---|---|---|---|---|---|---|
| 1 | 20.1 | 143 | 0 | 7.1 | 108.3 | 205.5 | 227.8 | 0.0 |
| 5 | 20.1 | 962 | 0 | 47.9 | 98.4 | 138.9 | 204.2 | 0.01 |
| 10 | 20.0 | 1972 | 0 | 98.5 | 97.8 | 107.8 | 201.5 | 0.02 |
| 25 | 20.1 | 4977 | 0 | 247.6 | 97.7 | 109.4 | 196.4 | 0.05 |
| 50 | 20.1 | 9702 | 0 | 483.1 | 99.7 | 118.0 | 130.1 | 0.12 |
| 100 | 20.1 | 14251 | 0 | 707.3 | 135.4 | 177.3 | 199.1 | 0.29 |
| 200 | 20.3 | 14826 | 0 | 731.3 | 251.1 | 339.3 | 597.9 | 0.31 |
