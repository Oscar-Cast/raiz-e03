# raiz-e03 — Proyecto RAÍZ como Código

Infraestructura de Grupo Litoral Café S.A. de C.V. reconstruible desde cero
(Administración Avanzada de Servicios · UV · FEI · LICIC).

> Reemplaza `eNN` por su número de equipo en: este README, `Makefile` (variable `EQUIPO`)
> e `inventario/group_vars/all/main.yml`.

## Equipo

| Rol | Persona | Matrícula | Servicios |
|---|---|---|---|
| Orquestador | <nombre> | <matrícula> | Nube (U7), automatización (U8), integración |
| Operador | Fátima | <matrícula> | Directorio e identidad (U5), correo (U3) |
| Operador | Abdel | <matrícula> | Virtualización (U6), almacenamiento (U4), monitoreo (U1), carga (U2) |

## Construir todo

```bash
make deps
make ping
make aplicar                 # entorno de desarrollo (VMs repartidas, vía Tailscale)
make aplicar ENTORNO=final   # reconstrucción completa con las IPs de la ficha
```

## Destruir

```bash
make nube-destruir           # recursos de nube (Terraform)
# VMs locales: ver docs/runbook.md
```

## Documentación

- **`docs/entregables.md` — entregables finales (índice)** · `docs/defensa.md` — guía de la defensa y del simulacro
- `docs/arquitectura.md` (diagrama) · `docs/as-built.md` · `docs/runbook.md` (con RTO) · `docs/costos.md` · `docs/declaracion-ia.md`
- `docs/ARRANQUE.md` — cómo poner a funcionar el equipo paso a paso (empieza aquí)
- `docs/registro-ficha.md` — datos nuevos que no estaban en la ficha (índice; un archivo por unidad en `docs/registro-ficha/`)
- `docs/adr/` — decisiones de arquitectura
- `CLAUDE.md` — reglas que siguen los agentes de Claude Code
