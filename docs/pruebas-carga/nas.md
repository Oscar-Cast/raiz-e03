# Pruebas de carga: nas

Generado por `pruebas/carga-nas.yml` (no editar a mano). Método y umbrales en
[README.md](README.md) y en el [ADR 0009](../adr/0009-pruebas-de-carga.md).

- **Objetivo**: ben-coa-nas01 (RAID 5 en /srv/nas)
- **Operación**: fio: lectura/escritura aleatoria de 64 KiB, 70 % lecturas, sin caché
- **Criterio**: p95 ≤ 50.0 ms y errores ≤ 1.0 %

## Corridas

| Fecha | Origen | Entorno | Usuarios simultáneos que aguanta | op/s en ese punto | p95 (ms) | op/s máximo |
|---|---|---|---|---|---|---|
| 2026-12-05 19:17 | ben-coa-nas01 | dev | 64 | 4718.8 | 34.3 | 5379.5 |
| 2026-12-05 19:21 | ben-coa-nas01 | dev | 64 | 4249.0 | 34.3 | 5588.3 |
| 2026-12-05 22:02 | ben-coa-nas01 | dev | 64 | 4681.1 | 33.8 | 5130.3 |
| 2026-12-05 22:06 | ben-coa-nas01 | dev | 64 | 4389.9 | 37.5 | 5650.4 |

## Reproducibilidad (últimas dos corridas)

- Usuarios que aguanta: 64 y 64 → mismo orden de magnitud
- op/s máximo: 5130.3 y 5650.4 → mismo orden de magnitud
- Veredicto: **reproducible** (criterio del issue #28: el mismo orden de magnitud).

## Detalle de la última corrida (2026-12-05 22:06)

Las latencias son solo de las operaciones exitosas; los errores se cuentan aparte.

| Usuarios | Duración (s) | Operaciones | Errores | op/s | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---|---|---|---|---|---|---|
| 1 | 20.0 | 79565 | 0 | 3978.1 | 0.4 | 0.8 | 1.0 |
| 2 | 20.0 | 103310 | 0 | 5165.2 | 0.7 | 1.3 | 1.7 |
| 4 | 20.0 | 113013 | 0 | 5650.4 | 1.4 | 2.5 | 3.4 |
| 8 | 20.0 | 110691 | 0 | 5533.4 | 2.8 | 5.0 | 6.6 |
| 16 | 20.0 | 106067 | 0 | 5301.2 | 4.3 | 8.5 | 11.2 |
| 32 | 20.0 | 101519 | 0 | 5072.4 | 6.0 | 14.2 | 20.6 |
| 64 | 20.0 | 88005 | 0 | 4389.9 | 12.8 | 37.5 | 57.4 |
| 128 | 20.0 | 78656 | 0 | 3909.9 | 28.4 | 92.8 | 133.7 |

CPU máxima ocupada durante la corrida (núcleos en uso / núcleos, según el monitoreo U1): ben-coa-nas01 0.99/1
