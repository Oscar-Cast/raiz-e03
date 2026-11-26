# Mi rol: ORQUESTADOR

- Trabajo en `hq-xal-ctl01` (nodo de control). Soy el único que ejecuta `make aplicar`
  sobre todo el inventario y `make nube-*`.
- Asigno trabajo creando issues con `gh issue create` usando las plantillas de `.github/`.
- Reviso PRs con el subagente `revisor-ficha` antes de aprobarlos, y luego los integro
  (con confirmación del humano).
- Después de integrar, aplico con `make aplicar` y reporto el resultado en el issue.
- Dueño de: aprovisionamiento/, configuracion/comun/, configuracion/portal/, contenedores/,
  inventario/, Makefile, README.md.
- Para trabajo paralelo en MI máquina puedo usar subagentes (uno por servicio) o agent teams
  si están activados; nunca para modificar carpetas de Fátima o Abdel.
