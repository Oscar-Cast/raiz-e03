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
| Bajas | Una cuenta dada de baja o una temporal vencida no inicia sesión (de inmediato) y sus sesiones del IdP se cierran en ≤ 2 min. **De punta a punta, en el portal: ≤ 7 min** (2 del temporizador + 5 de la revalidación del portal). Toda aplicación debe renovar el token cada 5 min o menos para cumplirlo, y no pedir `offline_access`: cerrar las sesiones de una baja no cubre las sesiones offline |

## Cómo llegar a `sso.litoralcafe.mx` en el laboratorio
- **Nombre:** no está en DNS. Resolverlo a la IP de `hq-xal-idp01` (10.10.1.13 en `lan`, o su IP de
  Tailscale en `dev`), por ejemplo en `/etc/hosts` del cliente.
- **Certificado:** autofirmado. Copiarlo de `hq-xal-idp01:/opt/keycloak/certs/tls.crt`
  (`ansible hq-xal-idp01 -m fetch -a "src=/opt/keycloak/certs/tls.crt dest=./ flat=true"`) y usarlo
  como CA de confianza; no desactivar la verificación.

## Clientes
| client_id | Aplicación | Responsable | Redirect URIs | Origen web | Secreto en el vault |
|---|---|---|---|---|---|
| `portal-trazabilidad` | Portal de trazabilidad (nube) | orquestador | `https://trazabilidad.litoralcafe.mx/auth/callback` | `https://trazabilidad.litoralcafe.mx` | `vault_oidc_portal_trazabilidad_secret` |
| `tienda` | Tienda en línea (nube) | orquestador | `https://tienda.litoralcafe.mx/auth/callback` | `https://tienda.litoralcafe.mx` | `vault_oidc_tienda_secret` |
| `monitoreo` | Monitoreo (hq-xal-mon01) | Abdel | `https://hq-xal-mon01.int.litoralcafe.mx/oauth2/callback` | `https://hq-xal-mon01.int.litoralcafe.mx` | `vault_oidc_monitoreo_secret` |
| `webmail` | Correo web | Fátima | `https://mail.litoralcafe.mx/*` | `https://mail.litoralcafe.mx` | `vault_oidc_webmail_secret` |

Cerrar sesión regresa a la raíz de la app (`<url>/`); PKCE `S256` obligatorio.

### Laboratorio (`idp_origenes_laboratorio`)
| client_id | Redirect URI | Tras cerrar sesión | Origen web |
|---|---|---|---|
| `portal-trazabilidad` | `http://nube-app01/auth/callback` | `http://nube-app01/` | `http://nube-app01` |
| `portal-trazabilidad` | `https://<portal_fqdn_publico>/auth/callback` | `https://<portal_fqdn_publico>/` | `https://<portal_fqdn_publico>` |
| `tienda` | `http://nube-app01/auth/callback` | `http://nube-app01/` | `http://nube-app01` |
| `monitoreo` | `https://hq-xal-mon01/oauth2/callback` | `https://hq-xal-mon01/` | `https://hq-xal-mon01` |

El portal y la tienda los sirve la misma app en nube-app01; va por HTTP porque solo se publica por
Tailscale (ADR 0002). Confirmado por el orquestador en el PR #42. `monitoreo` usa el nombre corto en
`dev` (MagicDNS) y en `lan` (entrada en `hosts` del navegador); lo pidió Abdel en el #54.
Los clientes aceptan estos orígenes en todos los entornos, también en `final`, donde simplemente no se usan.

URL pública del portal (#73, ADR 0014): si el inventario define `portal_fqdn_publico` (hoy
`raiz-e03-trazabilidad.northcentralus.cloudapp.azure.com`), `portal-trazabilidad` también la acepta.
Para que el inicio de sesión use esa URL, el portal debe mandar `https://<portal_fqdn_publico>/auth/callback`
como `redirect_uri`. El navegador sigue necesitando llegar a `sso.litoralcafe.mx` (Tailscale y la entrada
en `hosts`): el IdP no se publica en internet.

**Pendientes:**
- `webmail`: el correo Linux (#25) y el Windows (#36) no instalan correo web, así que no hay callback
  de laboratorio. Se define cuando exista un webmail; mientras, conserva `/*`.
