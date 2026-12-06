# Pruebas de carga: portal

Generado por `pruebas/carga-portal.yml` (no editar a mano). Método y umbrales en
[README.md](README.md) y en el [ADR 0009](../adr/0009-pruebas-de-carga.md).

- **Objetivo**: nube-app01 (http://nube-app01)
- **Operación**: GET /api/lotes/LC-HUA-2026-001, /trazabilidad/lote/LC-HUA-2026-001, /tienda
- **Criterio**: p95 ≤ 1000.0 ms y errores ≤ 1.0 %

## Corridas

| Fecha | Origen | Entorno | Usuarios simultáneos que aguanta | op/s en ese punto | p95 (ms) | op/s máximo | Usuarios reales estimados |
|---|---|---|---|---|---|---|---|
| 2026-12-05 19:24 | Loki | dev | 150 | 191.8 | 872.6 | 193.4 | 2085 |
| 2026-12-05 19:28 | Loki | dev | 150 | 192.8 | 865.7 | 194.2 | 2094 |

## Reproducibilidad (últimas dos corridas)

- Usuarios que aguanta: 150 y 150 → mismo orden de magnitud
- op/s máximo: 193.4 y 194.2 → mismo orden de magnitud
- Veredicto: **reproducible** (criterio del issue #28: el mismo orden de magnitud).

## Detalle de la última corrida (2026-12-05 19:28)

| Usuarios | Duración (s) | Operaciones | Errores | op/s | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---|---|---|---|---|---|---|
| 1 | 20.1 | 244 | 0 | 12.2 | 81.5 | 86.1 | 90.7 |
| 5 | 20.1 | 1165 | 0 | 58.0 | 85.2 | 91.8 | 96.9 |
| 10 | 20.1 | 2247 | 0 | 112.0 | 87.6 | 98.9 | 105.8 |
| 25 | 20.1 | 3673 | 0 | 182.5 | 134.8 | 161.8 | 187.5 |
| 50 | 20.2 | 3860 | 0 | 191.1 | 256.2 | 328.1 | 383.2 |
| 100 | 20.4 | 3913 | 0 | 192.0 | 508.8 | 608.8 | 779.3 |
| 150 | 20.7 | 3993 | 0 | 192.8 | 743.1 | 865.7 | 1111.4 |
| 200 | 20.9 | 4065 | 0 | 194.2 | 993.4 | 1082.2 | 6194.8 |

CPU máxima ocupada durante la corrida (núcleos en uso / núcleos, según el monitoreo U1): nube-app01 1.58/2, nube-db01 1.55/2
