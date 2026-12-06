# Rol `idp` (U5 · hq-xal-idp01)

Proveedor de identidad **Keycloak 26.8.2** en contenedor (Podman), realm **`litoralcafe`**,
federado con el directorio LDAP `dc=litoralcafe,dc=mx` (#23). Ver ADR 0006.

## Qué hace
1. Instala Podman, nginx y `ldap-utils` (paquetes de Debian) y descarga la imagen fijada
   `quay.io/keycloak/keycloak:26.8.2`.
2. Certificado TLS autofirmado para `sso.litoralcafe.mx` (también `hq-xal-idp01`, su FQDN, su IP de la
   ficha y 127.0.0.1) y copia el certificado del LDAP como CA de confianza (StartTLS).
3. Keycloak como servicio `systemd` (`Restart=always`), **solo en 127.0.0.1:8443** (gestión en
   127.0.0.1:9000), base `dev-file`, caché local, heap 768 MB.
4. **nginx en el 443** publica solo `/realms` y `/resources`. La consola (`/admin`) y el realm `master`
   responden únicamente desde `idp_redes_admin` (127.0.0.1, 10.10.0.0/16 y Tailscale); desde
   cualquier otra red, 404.
5. **Ansible entra con un cliente de servicio** (`raiz-ansible`, client credentials, secreto en el
   vault). En una instalación nueva lo crea el bootstrap de Keycloak; en una existente el rol lo crea
   o repara una vez con el admin humano. Keycloak 26.8 exige el scope `kc-admin-api` para la API de
   administración. Rotar `vault_idp_admin_password` ya no rompe el rol.
6. **Realm `master`**: OTP obligatorio para todos (flujo `navegador-master-mfa`) y `admin-cli` sin
   contraseña directa.
7. **Realm `litoralcafe`**:
   - federación LDAP **solo lectura con StartTLS** (cuenta `cn=idp,ou=servicios`), sincronización de
     cambios cada hora y completa cada día;
   - rol `admin` para el grupo **`ti`** y flujo `navegador-litoralcafe`: **OTP obligatorio para ese
     rol**; `admin-cli` sin contraseña directa;
   - 4 clientes OIDC confidenciales con PKCE S256, sin direct grant, con el scope **`groups`**
     (claim `groups` en `id_token`, `access_token` y `userinfo`).
8. **Bajas**: lee del LDAP las cuentas bloqueadas (`pwdAccountLockedTime`) o vencidas (`pwdEndTime`),
   las **deshabilita en Keycloak y cierra sus sesiones**. Una sola fuente de verdad: el LDAP. Además,
   el LDAP ya rechaza su contraseña (ppolicy).
9. Respaldo diario de `/opt/keycloak/data` (03:30, 7 días) en `/var/backups/keycloak`.

## Administrar desde la consola
Desde la red interna o Tailscale: `https://sso.litoralcafe.mx/admin/` (resolviendo `sso.litoralcafe.mx` a
hq-xal-idp01). El usuario `admin` configura su OTP en el primer inicio de sesión.

## Variables principales
| Variable | Por omisión |
|---|---|
| `idp_clientes` | los 4 clientes de la ficha |
| `idp_origenes_laboratorio` | Origen de laboratorio por cliente (portal y tienda: `http://nube-app01`); se le agregan callback, cierre de sesión y origen web (ver `docs/contratos/oidc.md`) |
| `idp_redes_admin` | 127.0.0.1, 10.10.0.0/16, 100.64.0.0/10 |
| `idp_grupo_mfa` / `idp_rol_admin` | `ti` / `admin` |

## Secretos (vault)
| Variable | Uso |
|---|---|
| `vault_idp_admin_password` | Admin humano del realm master (solo bootstrap) |
| `vault_idp_ansible_client_secret` | Cliente de servicio de Ansible |
| `vault_ldap_bind_idp_password` | Cuenta `cn=idp,ou=servicios` del LDAP |
| `vault_oidc_<cliente>_secret` | Secreto de cada cliente OIDC |

## Probar
```
make lint
make probar LIMITE=hq-xal-ldap01,hq-xal-idp01 ENTORNO=dev   # dos veces; la segunda con changed=0
curl -k --resolve sso.litoralcafe.mx:443:<ip de hq-xal-idp01> \
  https://sso.litoralcafe.mx/realms/litoralcafe/.well-known/openid-configuration
```
