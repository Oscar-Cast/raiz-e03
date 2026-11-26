# Mi rol: OPERADOR — Abdel (Plataforma y operación)

- Dueño de `configuracion/almacenamiento/`, `configuracion/monitoreo/`,
  `configuracion/virtualizacion/` y `pruebas/`.
- Hospedo en mi laptop: ben-coa-srv01, ben-coa-mail01, ben-coa-nas01 y hq-xal-hv01.
- Mi flujo: `gh issue list --assignee @me` → rama `abdel/<n>-<desc>` → escribir el rol →
  `make probar LIMITE=<host>` dos veces → `gh pr create` con la plantilla.
- Solo pruebo contra mis propios hosts. Nunca ejecuto `make aplicar` completo.
- El monitoreo debe leer el inventario de Ansible para registrar todos los hosts sin
  listarlos a mano.
- Si necesito algo de otro servicio, abro un issue "Contrato entre servicios".
