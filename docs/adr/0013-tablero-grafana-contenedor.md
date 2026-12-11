# ADR 0013 — Tablero del monitoreo: Grafana en contenedor detrás del mismo inicio de sesión

- Estado: aceptado
- Fecha: 2026-12-11
- Autor: Abdel (U1, issue #94)

## Contexto
El enunciado pide como evidencia de U1 un **"tablero con todos los hosts en verde"**. El video final
(entregable 7) termina en el tablero de monitoreo, y en la defensa se muestra en los 5 minutos de
"estado del sistema". Con los ADR 0008 y 0010 el monitoreo funcionaba, pero lo que se ve en
`https://hq-xal-mon01/` es la interfaz de Prometheus: una consulta y la lista de *Targets*, sin
paneles. Grafana había quedado pendiente porque no está en Debian main, el login tenía que ser OIDC
y mon01 tiene 1 GB de RAM.

Desde entonces cambiaron dos cosas: el login ya lo resuelve Apache con `mod_auth_openidc` (ADR
0010), y el equipo ya corre un servicio en Podman con imagen de versión fija (Keycloak en idp01,
ADR 0006).

## Decisión
**Grafana OSS 13.0.2 en Podman en mon01**, con el mismo patrón que Keycloak, configurado por el rol
`monitoreo` (`tasks/grafana.yml`):

- **Imagen oficial con versión fija** (`docker.io/grafana/grafana-oss:13.0.2`, `mon_grafana_imagen`).
  Se cambia de versión editando esa variable; nunca `latest`. Unidad systemd propia (`grafana.service`)
  con `Restart=always` y tope de memoria de 300 MB (`--memory`).
- **Solo en 127.0.0.1:3000** (`--network host`, así llega a Prometheus, que también escucha solo en
  localhost). Desde fuera se entra por **Apache en `/grafana/`**, que ya exige sesión OIDC del grupo
  `ti` con OTP para todo el sitio. Apache pasa el usuario de la sesión en `X-WEBAUTH-USER`
  (`RequestHeader set`, que reemplaza lo que mande el navegador) y Grafana lo acepta con
  **`auth.proxy`** solo desde 127.0.0.1. Sin formulario de login, sin basic auth, sin anónimo; los
  usuarios entran como `Viewer`. No hace falta otro cliente OIDC y el MFA sigue igual.
- **Todo provisionado por código**: la fuente de datos (Prometheus local) y el tablero
  `files/raiz-estado.json` se montan de solo lectura. El tablero no se edita en la interfaz
  (`allowUiUpdates: false`) y es la página de inicio. Contiene:
  - estado de **cada host por sede** (HQ-XAL, BEN-COA, BEN-COR, NUBE) en verde/rojo, con la misma
    regla que la alerta `HostCaido` (responde a ping o a SSH);
  - salud de los servicios (sondas de blackbox: `/salud` del portal y el DNS interno);
  - alertas activas (`ALERTS`, sin `Watchdog`);
  - CPU, RAM y disco de los hosts Linux (node_exporter).
- **Cuenta local de administración** (`raiz-grafana-local`, nombre que no existe en el LDAP) con
  clave aleatoria generada una vez en mon01 (`/etc/raiz-grafana/admin.clave`, 0400). No va en el
  repositorio; solo la usa la verificación desde mon01.
- **Sin llamadas a internet** desde Grafana (estadísticas, noticias, actualizaciones y plugins
  preinstalados desactivados) y sin Grafana Live, que no se usa.
- **Verificación** (`pruebas/verificaciones/monitoreo.yml`): Grafana responde, el tablero está
  provisionado con sus paneles, el 3000 no se alcanza desde fuera de mon01 y, sin sesión,
  `/grafana/` manda al IdP aunque se mande un `X-WEBAUTH-USER` falso.

**Cuenta como servicio en contenedor** para el requisito de "al menos tres servicios en
contenedores" (#75), junto con Keycloak (Podman) y el DNS interno (LXC, ADR 0012).

## Alternativas consideradas
- **Seguir solo con la interfaz de Prometheus**: no hay paneles ni nada que muestre "todos los
  hosts en verde" de un vistazo, que es lo que pide la evidencia de U1.
- **Grafana desde el repositorio APT de Grafana Labs**: rompe la regla del ADR 0008 de no agregar
  repositorios externos al sistema. La imagen con versión fija deja la versión en el código y se
  quita sin dejar nada en el sistema.
- **Grafana con su propio cliente OIDC** (`auth.generic_oauth`): un segundo cliente en el IdP, otro
  secreto en el vault y otra sesión que mantener. Con `auth.proxy` detrás de Apache, el inicio de
  sesión, las bajas y los tiempos de sesión del ADR 0010 aplican igual a Grafana.
- **Subir mon01 a 2 GB**: no hizo falta. Medido en mon01: Grafana usa 110–135 MB y a mon01 le
  quedan unos 300 MB disponibles. Si en la defensa se ve justo, el orquestador sube la RAM en
  `aprovisionamiento/` sin tocar este rol.

## Consecuencias
- **Costo**: $0. Software libre (AGPL) en la VM que ya existe; ~135 MB de RAM y ~500 MB de disco
  de la imagen.
- **Quién más lo entiende**: el tablero es un JSON versionado y legible; la configuración de Grafana
  está en un solo archivo de entorno (`templates/grafana.env.j2`); el patrón del contenedor es el
  mismo de Keycloak.
- **Qué le decimos al auditor**: entra con la cuenta de TI y OTP a `https://hq-xal-mon01/grafana/`
  y ve todos los hosts por sede; al apagar una VM su cuadro se pone rojo y llega `HostCaido` por
  correo (`pruebas/monitoreo-alerta.yml`). Nada del tablero se configuró a mano: si se borra mon01,
  el rol lo deja igual.
- **Limitaciones**: Windows y la nube solo tienen estado (ping/SSH), no CPU/RAM/disco, hasta que
  haya `windows_exporter` y agente en la nube (ADR 0008). Las preferencias que un usuario cambie
  en Grafana (p. ej. su tema) viven en la base SQLite de mon01, no en el repo; el tablero no.
- Actualiza el ADR 0008 (Grafana pendiente) y el ADR 0010 (alternativa "Grafana con OIDC").
