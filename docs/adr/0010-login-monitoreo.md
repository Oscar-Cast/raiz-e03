# ADR 0010 — Inicio de sesión del monitoreo con Apache y mod_auth_openidc

- Estado: aceptado
- Fecha: 2026-12-06
- Autor: Abdel

## Contexto
La interfaz de Prometheus en `hq-xal-mon01` (U1, issue #27) no tenía inicio de sesión: la limitaba
solo el firewall (gestión, ctl01 y la tailnet), así que cualquiera en la tailnet veía el estado de
todos los servidores. La ficha pide un cliente OIDC por aplicación, y el IdP (ADR 0006) ya tiene el
cliente `monitoreo`, pero con callback `/*` porque faltaba decidir qué va delante de Prometheus
(`docs/contratos/oidc.md`). Prometheus no trae login propio, y mon01 es pequeña (1 vCPU, 1 GB).

## Decisión
- **Apache** con **mod_auth_openidc** (`libapache2-mod-auth-openidc` 2.4.17, Debian main) delante
  de Prometheus. Apache sirve HTTPS en el 443 y pasa a `127.0.0.1:9090`; Prometheus,
  Alertmanager y blackbox solo escuchan en localhost.
- Cliente OIDC **`monitoreo`**, Authorization Code con **PKCE S256**, callback
  **`https://hq-xal-mon01.int.litoralcafe.mx/oauth2/callback`** (en el laboratorio
  `https://hq-xal-mon01/oauth2/callback`).
- Solo entran los miembros del grupo **`ti`** (claim `groups`); a ellos el IdP les pide el OTP.
- **Bajas:** el token de acceso (300 s en Keycloak) se renueva cuando le quedan menos de 240 s;
  si el IdP rechaza la renovación, la sesión de Apache se descarta. Una baja pierde el acceso en
  cerca de un minuto, no al caducar la sesión (8 h).
- Certificado web autofirmado generado en mon01, como el del correo y el del IdP.

## Alternativas consideradas
- **oauth2-proxy**: es el más usado para esto, pero no está en Debian; habría que bajar el binario
  de GitHub y actualizarlo a mano (contra la regla del ADR 0008 de no usar repositorios externos),
  y además poner Apache o nginx delante para el HTTPS. Dos piezas en lugar de una.
- **Grafana con OIDC** (lo que decía el ADR 0008): da paneles, pero no está en Debian main
  (repositorio de Grafana Labs), pesa más para 1 GB de RAM y no protege la interfaz ni la API de
  Prometheus, que seguiría abierta en la tailnet. (Después Grafana sí se agregó, pero como
  tablero detrás de este mismo Apache con `auth.proxy`, sin un segundo cliente OIDC: ADR 0013.)
- **Solo fijar el callback en el IdP** sin poner nada delante: deja Prometheus sin login.

## Consecuencias
- **Costo**: cero; dos paquetes de Debian en una VM que ya existe.
- **Quién más lo entiende**: Apache es conocido por todo el equipo; toda la configuración del login
  está en una plantilla (`apache-monitoreo.conf.j2`).
- **Qué le decimos al auditor**: Prometheus solo se ve con una cuenta de TI del directorio y OTP;
  una baja pierde el acceso en un minuto. La verificación del rol y `pruebas/verificaciones/monitoreo.yml`
  comprueban que el 9090 no se alcanza desde fuera y que sin sesión el 443 manda al IdP con PKCE S256.
- **Limitaciones**: las pruebas que consultan Prometheus lo hacen desde mon01 (127.0.0.1:9090). Las
  sesiones viven en la memoria de Apache: reiniciarlo obliga a volver a iniciar sesión. El
  certificado se genera una sola vez; si cambian los nombres de mon01 hay que borrarlo para que se
  regenere. Alertmanager sigue viéndose solo por túnel SSH.
- Depende de que el IdP registre el callback y el origen de laboratorio (issue de contrato a U5).
