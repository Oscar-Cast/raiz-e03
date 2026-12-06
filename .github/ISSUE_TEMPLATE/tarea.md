---
name: Tarea
about: Trabajo asignado por el orquestador a un operador
labels: []
---

## Unidad y servicio
<!-- p. ej. U5 · Directorio LDAP · hq-xal-ldap01 -->

## Qué hay que construir

## Criterios de aceptación
- [ ] El rol es idempotente (segunda ejecución con `changed=0`)
- [ ] `make probar LIMITE=<host>` funciona
- [ ] Respeta las convenciones de la ficha (nombres, IPs, DNS, OUs)
- [ ] Sin secretos en el repo (usa variables `vault_*`)
- [ ] ADR o nota en `docs/` si hubo una decisión de diseño
- [ ] Datos nuevos registrados en `docs/registro-ficha/<unidad>.md`

## Depende de
<!-- #issue -->
