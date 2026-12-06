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

## Reproducibilidad (últimas dos corridas)

- Usuarios que aguanta: 64 y 64 → mismo orden de magnitud
- op/s máximo: 5379.5 y 5588.3 → mismo orden de magnitud
- Veredicto: **reproducible** (criterio del issue #28: el mismo orden de magnitud).

## Detalle de la última corrida (2026-12-05 19:21)

| Usuarios | Duración (s) | Operaciones | Errores | op/s | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---|---|---|---|---|---|---|
| 1 | 20.0 | 74596 | 0 | 3729.6 | 0.4 | 0.8 | 1.1 |
| 2 | 20.0 | 105760 | 0 | 5287.7 | 0.6 | 1.3 | 1.7 |
| 4 | 20.0 | 100052 | 0 | 5002.3 | 1.5 | 3.0 | 3.9 |
| 8 | 20.0 | 96096 | 0 | 4803.8 | 3.1 | 6.1 | 8.3 |
| 16 | 20.0 | 111778 | 0 | 5588.3 | 4.2 | 8.3 | 11.1 |
| 32 | 20.0 | 99824 | 0 | 4987.5 | 6.2 | 14.5 | 21.6 |
| 64 | 20.0 | 89782 | 0 | 4249.0 | 12.4 | 34.3 | 52.2 |
| 128 | 20.0 | 63188 | 0 | 3147.1 | 25.8 | 76.0 | 125.3 |

CPU máxima ocupada durante la corrida (núcleos en uso / núcleos, según el monitoreo U1): ben-coa-nas01 1.02/1
