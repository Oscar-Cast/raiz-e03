# ADR 0006 — Proveedor de identidad: Keycloak en Podman

- Estado: propuesto
- Fecha: 2026-11-30
- Autor: Fátima

## Contexto
U5: un empleado despedido de Córdoba conservó acceso una semana y la auditoría exige MFA. La ficha
pide un IdP con realm `litoralcafe`, un cliente OIDC por aplicación (portal-trazabilidad, tienda,
monitoreo, webmail) y MFA obligatorio para cuentas administrativas, federado con el LDAP central.
El issue #24 pide un contenedor y la URL `/realms/litoralcafe/.well-known/openid-configuration`.
La VM `hq-xal-idp01` tiene 2 GB de RAM y 2 núcleos.

## Decisión
- **Keycloak 26.8.2** (imagen oficial fijada por versión): tiene realms, federación LDAP, flujos
  condicionales de MFA y API de administración con módulos idempotentes de Ansible
  (`community.general.keycloak_*`).
- **Podman** de Debian con un servicio `systemd`, sin repositorios externos ni colecciones nuevas.
- Base de datos **`dev-file`** (H2 en disco) y caché local: un solo nodo, sin PostgreSQL extra
  que no cabría en 2 GB.
- **MFA**: rol de realm `admin` asignado al grupo `ti` del LDAP y un flujo de navegador que exige
  OTP cuando el usuario tiene ese rol. Los clientes no permiten direct grant.
- TLS con certificado autofirmado en el laboratorio.

## Alternativas consideradas
- **Authelia**: muy ligero, pero no tiene realms ni la URL que pide el issue.
- **Keycloak con PostgreSQL**: lo recomendado en producción; no cabe en la VM junto con Keycloak.
- **MFA para todos**: más simple, pero la ficha lo pide solo para cuentas administrativas y
  añadiría fricción al personal de planta y a los temporales.

## Consecuencias
- Costo: $0 en licencias; ~1 GB de RAM en la VM.
- Quién más lo entiende: Keycloak es el IdP de código abierto más usado; la configuración vive en
  el rol, no en la consola.
- Para el auditor: el inicio de sesión de un administrador sin OTP queda bloqueado (probado con
  `rsolis`), y las aplicaciones solo usan Authorization Code con PKCE.
- Riesgos: `dev-file` no es para producción (al reconstruir, el rol recrea toda la configuración;
  solo se pierden los OTP enrolados y las sesiones). Keycloak no evalúa `shadowExpire` del LDAP:
  una baja debe deshabilitarse también en el realm (mejora pendiente).
