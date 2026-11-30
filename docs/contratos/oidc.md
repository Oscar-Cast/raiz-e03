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
| Scopes | `openid profile email` |
| Grupos | Los de `ou=grupos` del LDAP (`ti`, `calidad-exportacion`, `planta-<sitio>`) |
| MFA | OTP obligatorio para el rol `admin` (miembros de `ti`) |
| Certificado | Autofirmado en el laboratorio: confiar en el `tls.crt` de `hq-xal-idp01` o usar verificación relajada solo en `dev` |

En el laboratorio `sso.litoralcafe.mx` no está en DNS: resolverlo a la IP de `hq-xal-idp01`
(10.10.1.13 en `lan`, o su IP de Tailscale en `dev`), por ejemplo en `/etc/hosts` del cliente.

## Clientes
| client_id | Aplicación | Responsable | Redirect URIs | Origen web | Secreto en el vault |
|---|---|---|---|---|---|
| `portal-trazabilidad` | Portal de trazabilidad (nube) | orquestador | `https://trazabilidad.litoralcafe.mx/*` | `https://trazabilidad.litoralcafe.mx` | `vault_oidc_portal_trazabilidad_secret` |
| `tienda` | Tienda en línea (nube) | orquestador | `https://tienda.litoralcafe.mx/*` | `https://tienda.litoralcafe.mx` | `vault_oidc_tienda_secret` |
| `monitoreo` | Monitoreo (hq-xal-mon01) | Abdel | `https://hq-xal-mon01.int.litoralcafe.mx/*` | `https://hq-xal-mon01.int.litoralcafe.mx` | `vault_oidc_monitoreo_secret` |
| `webmail` | Correo web | Fátima | `https://mail.litoralcafe.mx/*` | `https://mail.litoralcafe.mx` | `vault_oidc_webmail_secret` |

¿Necesitas otra redirect URI (por ejemplo, una ruta exacta de callback)? Abre un issue
"Contrato entre servicios" y se agrega en `idp_clientes` del rol.
