# Contrato: clientes OIDC del IdP (Fátima)

El proveedor de identidad es Keycloak en `hq-xal-idp01` (rol `idp`, #24). Este archivo dice lo que
necesita cada aplicación para iniciar sesión con OIDC. **Los secretos no van aquí: están en el
vault** (`vault_oidc_<cliente>_secret`).

## Datos comunes
| Dato | Valor |
|---|---|
| Realm | `litoralcafe` |
| Issuer | `https://sso.litoralcafe.mx/realms/litoralcafe` |
| Descubrimiento | `https://sso.litoralcafe.mx/realms/litoralcafe/.well-known/openid-configuration` |
| Flujo | Authorization Code con **PKCE S256** (sin direct grant ni implícito) |
| Autenticación del cliente | `client_secret_basic` / `client_secret_post` |
| Scopes | `openid profile email` (el claim `groups` va siempre) |
| Grupos | Claim **`groups`** (sin ruta) en `id_token`, `access_token` y `userinfo`: `ti`, `calidad-exportacion`, `planta-<sitio>` |
| MFA | OTP obligatorio para el rol `admin` (miembros de `ti`) |
| Bajas | Una cuenta dada de baja o una temporal vencida no inicia sesión y sus sesiones se cierran |

## Cómo llegar a `sso.litoralcafe.mx` en el laboratorio
- **Nombre:** no está en DNS. Resolverlo a la IP de `hq-xal-idp01` (10.10.1.13 en `lan`, o su IP de
  Tailscale en `dev`), por ejemplo en `/etc/hosts` del cliente.
- **Certificado:** autofirmado. Copiarlo de `hq-xal-idp01:/opt/keycloak/certs/tls.crt`
  (`ansible hq-xal-idp01 -m fetch -a "src=/opt/keycloak/certs/tls.crt dest=./ flat=true"`) y usarlo
  como CA de confianza; no desactivar la verificación.

## Clientes
| client_id | Aplicación | Responsable | Redirect URIs | Origen web | Secreto en el vault |
|---|---|---|---|---|---|
| `portal-trazabilidad` | Portal de trazabilidad (nube) | orquestador | `https://trazabilidad.litoralcafe.mx/*` | `https://trazabilidad.litoralcafe.mx` | `vault_oidc_portal_trazabilidad_secret` |
| `tienda` | Tienda en línea (nube) | orquestador | `https://tienda.litoralcafe.mx/*` | `https://tienda.litoralcafe.mx` | `vault_oidc_tienda_secret` |
| `monitoreo` | Monitoreo (hq-xal-mon01) | Abdel | `https://hq-xal-mon01.int.litoralcafe.mx/*` | `https://hq-xal-mon01.int.litoralcafe.mx` | `vault_oidc_monitoreo_secret` |
| `webmail` | Correo web | Fátima | `https://mail.litoralcafe.mx/*` | `https://mail.litoralcafe.mx` | `vault_oidc_webmail_secret` |

**Pendiente de acordar:** las redirect URIs de laboratorio, con el callback exacto de cada app (por
ejemplo, `https://nube-app01.../oidc/callback` o `https://hq-xal-mon01.../oauth2/callback`). Se
agregan en `idp_redirects_laboratorio` del rol; cuando estén, se reemplaza también el `/*` de
producción por el callback exacto.
