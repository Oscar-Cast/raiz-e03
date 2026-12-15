# Portal de trazabilidad y tienda (U7) — dueño: orquestador

| Rol | Host | Qué hace |
|---|---|---|
| `trazabilidad_db/` | nube-db01 (10.20.2.10) | PostgreSQL 17 de Debian; base `trazabilidad`, usuario `portal` (`vault_db_password`); solo acepta conexiones `hostssl` desde los hosts del grupo `app` |
| `portal/` | nube-app01 (10.20.1.10) | Docker + Compose; construye `contenedores/portal/` y lo publica con Caddy: HTTPS a internet, HTTP 80 solo a Tailscale (ADR 0014) |

La app (`contenedores/portal/`, FastAPI) crea su esquema al arrancar y carga datos de
demostración si la base está vacía.

## Cómo se usa
Solo por la tailnet (ADR 0002: sin IP pública):

- **Pública:** `https://raiz-e03-trazabilidad.northcentralus.cloudapp.azure.com/trazabilidad` (certificado de Let's Encrypt, #73). Por HTTP a ese nombre redirige a HTTPS.
- `http://nube-app01/trazabilidad`: consulta de lotes para el importador (por Tailscale).
- `http://nube-app01/api/lotes/LC-HUA-2026-001`: lo mismo en JSON.
- `http://nube-app01/tienda`: catálogo.
- `http://nube-app01/salud`: estado de la app y de la base (para el monitoreo, U1).

## Probar
```
make probar LIMITE=nube-db01    # dos veces: la segunda con changed=0
make probar LIMITE=nube-app01
curl -s http://nube-app01/salud
```

## Inicio de sesión (OIDC)
Contra el IdP de `hq-xal-idp01` (realm `litoralcafe`, `docs/contratos/oidc.md`), con un cliente por
aplicación: **`portal-trazabilidad`** para la vista interna y **`tienda`** para la cuenta de quien
compra. Usa Authorization Code con PKCE S256 y el secreto de cada cliente (`vault_oidc_*`).

| Ruta | Sesión | Quién entra |
|---|---|---|
| `/trazabilidad`, `/trazabilidad/lote/<código>`, `/api/lotes/<código>`, `/tienda` | No | Cualquiera (es lo que consulta el importador) |
| `/trazabilidad/interno` | `portal-trazabilidad` | Grupos `ti`, `calidad-exportacion` y `planta-<sitio>`; el resto ve 403 |
| `/tienda/cuenta` | `tienda` | Cualquier cuenta del directorio |
| `/auth/entrar`, `/auth/callback`, `/auth/salir` (POST) | — | Inicio y cierre de sesión (cierra también la sesión del IdP) |

- El rol copia el certificado autofirmado del IdP desde `hq-xal-idp01` y lo usa como CA: nunca se
  desactiva la verificación de TLS.
- `sso.litoralcafe.mx` no está en DNS: el contenedor lo resuelve con `extra_hosts` a la dirección con
  la que nube-app01 llega a `hq-xal-idp01` (Tailscale en `dev`).
- Una sesión abierta con un cliente no sirve para la otra aplicación: se pide el token del cliente
  correcto (el SSO del IdP evita volver a escribir la contraseña).
- La cookie solo lleva un identificador al azar, firmado con una clave que se genera una vez en el
  host (`/opt/portal/sesion.secreto`, 0600; no está en el repo). En `final` la cookie es solo HTTPS;
  en el laboratorio es `Secure` en las respuestas por HTTPS (la URL pública) y no en `http://nube-app01`.
- **Dos entradas, un inicio de sesión (#73):** el portal de trazabilidad se puede abrir por la URL
  pública (HTTPS) o por `http://nube-app01` (Tailscale). La app manda al IdP el `redirect_uri` del mismo
  origen por el que llegó (`portal_urls_trazabilidad`); el IdP acepta los dos (#103). Tienda no se
  publica: su inicio de sesión solo funciona por su URL de laboratorio o la de `final`.
  Los tokens viven en la tabla `sesiones` de PostgreSQL (tope de 8 h). Al renovar se guardan el
  `id_token` y el `refresh_token` nuevos, así que al salir se manda un `id_token_hint` vigente.
- **La tabla `sesiones` guarda `refresh_token` en claro.** Hoy solo la lee `portal`, el único
  usuario de la base en nube-db01 y su dueño. Si se agrega otro usuario de PostgreSQL (reportes,
  respaldo, etc.), no se le da acceso a esa tabla.
- **Inactividad:** el realm cierra la sesión del IdP tras 30 min sin uso (SSO Session Idle de
  Keycloak, valor por omisión: el rol `idp` no lo cambia). Quien deje la pestaña quieta más de 30 min tendrá que volver a entrar al pasar la
  siguiente revalidación: es lo esperado, no un error.
- **Bajas:** cada 5 min (`SESION_REVALIDAR_S`) el portal renueva el token con el IdP. Si la cuenta se
  dio de baja, venció o su sesión se cerró en el IdP, el IdP lo rechaza y la sesión del portal se
  borra. Si el IdP no responde, la sesión tampoco se extiende. Una baja en el LDAP pierde el acceso
  en ≤ 7 min: hasta 2 min hasta que `bajas-keycloak.timer` de hq-xal-idp01 la deshabilita en el IdP
  (#56) más hasta 5 min de revalidación del portal.
- `extra_hosts` fija la IP de `hq-xal-idp01` al aplicar el rol: si cambia (p. ej. su IP de
  Tailscale), hay que volver a aplicar `make probar LIMITE=nube-app01`.
- Como `ti` tiene MFA obligatorio, a quien sea de `ti` el IdP le pide el OTP.

**Para probar desde el navegador** (laptop en la tailnet): agrega a tu archivo `hosts`
`<IP de Tailscale de hq-xal-idp01>  sso.litoralcafe.mx` (sácala con `tailscale ip -4 hq-xal-idp01`; cambia si se recrea la VM) y acepta su certificado
autofirmado. Después abre `http://nube-app01/` → «Personal» o «Mi cuenta».

## Pendiente
- Nombres `tienda.` y `trazabilidad.litoralcafe.mx`: no controlamos el dominio. En la tailnet se
  usa el nombre MagicDNS `nube-app01`.
