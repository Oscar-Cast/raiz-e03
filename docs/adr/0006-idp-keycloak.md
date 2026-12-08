# ADR 0006 — Proveedor de identidad: Keycloak en Podman

- Estado: propuesto
- Fecha: 2026-12-05
- Autor: Fátima

## Contexto
U5: un empleado despedido de Córdoba conservó acceso una semana y la auditoría exige MFA. La ficha
pide un IdP con realm `litoralcafe`, un cliente OIDC por aplicación (portal-trazabilidad, tienda,
monitoreo, webmail) y MFA obligatorio para cuentas administrativas, federado con el LDAP central.
El issue #24 pide un contenedor y la URL `/realms/litoralcafe/.well-known/openid-configuration`.
La VM `hq-xal-idp01` tiene 2 GB de RAM y 2 núcleos.

## Decisión
- **Keycloak 26.8.2** (imagen oficial fijada por versión): realms, federación LDAP, flujos
  condicionales de MFA y API de administración con módulos idempotentes de Ansible
  (`middleware_automation.keycloak.keycloak_*`, que `community.general` 14 ya solo redirige).
- **Podman** de Debian con un servicio `systemd`, sin repositorios externos ni colecciones nuevas.
- **nginx delante**: publica solo `/realms` y `/resources`; `/admin` y el realm `master` solo desde las
  redes internas. Keycloak escucha únicamente en 127.0.0.1.
- Base de datos **`dev-file`** (H2 en disco) y caché local: un solo nodo, sin PostgreSQL extra
  que no cabría en 2 GB. Respaldo diario de los datos (OTP enrolados).
- **MFA**: rol de realm `admin` asignado al grupo `ti` del LDAP y un flujo de navegador que exige
  OTP cuando el usuario tiene ese rol. En `master`, OTP para todos. Ningún cliente permite direct grant.
- **Bajas**: el LDAP las bloquea con `ppolicy` (el bind falla) y un temporizador en hq-xal-idp01,
  leyendo el mismo LDAP cada 2 min, las deshabilita en Keycloak y cierra sus sesiones. Nadie lo hace a
  mano ni hace falta correr Ansible. Usa un cliente propio (`raiz-bajas`) que solo gestiona usuarios
  del realm, no el de Ansible, que administra todo Keycloak.
- **Automatización**: un cliente de servicio (client credentials) con el scope `kc-admin-api`, no
  la contraseña del admin humano.
- TLS con certificado autofirmado en el laboratorio; StartTLS hacia el LDAP.

## Alternativas consideradas
- **Authelia**: muy ligero, pero no tiene realms ni la URL que pide el issue.
- **Keycloak con PostgreSQL**: lo recomendado en producción; no cabe en la VM junto con Keycloak.
- **MFA para todos**: más simple, pero la ficha lo pide solo para cuentas administrativas y
  añadiría fricción al personal de planta y a los temporales.
- **`KC_HOSTNAME_ADMIN`** para separar la consola: los tokens del cliente de servicio dejaban de
  validar en la API de administración; se optó por restringir por red en nginx.

## Consecuencias
- Costo: $0 en licencias; ~1 GB de RAM en la VM.
- Quién más lo entiende: Keycloak es el IdP de código abierto más usado; la configuración vive en
  el rol, no en la consola.
- Para el auditor: un administrador sin OTP no entra (probado con `rsolis` y con el admin de
  `master`), una baja no inicia sesión (probado con `turibe`) y las aplicaciones solo usan
  Authorization Code con PKCE.
- Riesgos: `dev-file` no es para producción (al reconstruir, el rol recrea la configuración; los OTP
  enrolados se recuperan del respaldo). Reactivar a alguien dado de baja es manual: quitarlo de la
  lista de bajas no lo rehabilita en Keycloak, a propósito.
- `raiz-bajas` tiene más alcance del que usa: `manage-users` también permite crear usuarios, cambiar
  contraseñas y asignar roles del realm (incluido `admin`). Es lo mínimo sin permisos finos; por eso su
  secreto solo lo lee root en hq-xal-idp01. Más adelante, valorar los permisos finos de Keycloak 26.
- Al dar de baja se cierran las sesiones normales, no las offline. Hoy ninguna aplicación pide
  `offline_access`; si alguna lo necesita, antes hay que revocarlas también en `bajas-keycloak`.
