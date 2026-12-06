# ADR 0009 — Pruebas de carga con un generador propio en Python y escalones de usuarios

- Estado: propuesto
- Fecha: 2026-12-05
- Autor: Abdel

## Contexto
U2 (issue #28) pide saber, antes de la temporada alta, cuántos usuarios simultáneos aguanta cada
servicio, con pruebas que corran desde `hq-xal-ctl01` con `make`, resultados en `docs/` y dos
corridas que den el mismo orden de magnitud. Los servicios son distintos (web, archivos,
directorio) y el nodo de control lo administra otra persona: no conviene que la prueba dependa de
instalarle herramientas.

## Decisión
- **Generador propio** (`pruebas/carga/carga.py`) con solo la biblioteca estándar de Python, que
  ya está en ctl01 porque Ansible la necesita. Hace carga HTTP (portal) y LDAP (AD, búsqueda
  anónima del rootDSE con los mensajes LDAP armados a mano, sin credenciales).
- **NAS con fio en el propio NAS**: lo que se satura en un NAS es el disco y el RAID; fio es el
  estándar para medirlos. Se instala solo durante la prueba (y se desinstala al terminar si no
  estaba), y la prueba solo usa el espacio que deja libre 1 GiB del arreglo, que es el mismo de
  los recursos y los respaldos.
- **Escalones de usuarios sin pausa** y un **umbral de p95 por servicio** (1 s web, 50 ms por
  bloque en el NAS, 500 ms LDAP) con ≤ 1 % de errores. La capacidad es el último escalón que se
  aguanta. Para la web se estima además la cantidad de personas reales con la ley de Little.
- Un playbook por servicio (`pruebas/carga-<servicio>.yml`) que primero corre la **verificación
  funcional** del servicio (`pruebas/verificaciones/`), que también usa U8 (`pruebas/verificar.yml`,
  que corre todas aunque alguna falle y resume al final).
- Cada corrida se guarda en JSON y regenera un informe en Markdown que compara las dos últimas.
- Se anota la CPU que usaron los servidores, leída del monitoreo (U1), y la del propio generador,
  para saber qué se saturó.

## Alternativas consideradas
- **k6, Locust, JMeter**: más completos, pero no vienen en Debian main (k6, JMeter) o piden
  instalar paquetes de pip y abrir una interfaz web (Locust); habría que instalarlos en ctl01, que
  administra el orquestador.
- **ab / wrk** (Debian): solo HTTP, y `ab` no reutiliza bien conexiones con muchos usuarios;
  igual se necesitaría otra herramienta para LDAP y el NAS.
- **Medir el NAS por SMB desde otra VM**: más realista, pero hoy no hay cuentas de Samba (llegan
  con el directorio, U5). Queda como mejora.

## Consecuencias
- **¿Cuánto cuesta?** Nada en licencias. Una corrida dura 3–5 min por servicio; en Azure consume
  unos minutos de CPU de VMs que ya están pagadas con el crédito de estudiante.
- **¿Quién más lo entiende?** El generador es un archivo de ~530 líneas comentadas, sin
  dependencias; los informes se leen sin herramientas.
- **¿Qué le digo al auditor?** Los resultados están versionados con fecha, origen y entorno; las
  limitaciones (enlace Tailscale en `dev`, NAS sin SMB, VMs *burstable*) están en
  `docs/pruebas-carga/README.md`.
- Hallazgo: el portal abre una conexión TLS nueva a PostgreSQL por petición; un *pool* de
  conexiones subiría su capacidad sin cambiar el tamaño de las VMs (recomendación para U7).
