# Rol `idp` (U5 · hq-xal-idp01)

Proveedor de identidad **Keycloak 26.8.2** en contenedor (Podman), realm **`litoralcafe`**,
federado con el directorio LDAP `dc=litoralcafe,dc=mx` (#23). Ver ADR 0006.

## Qué hace
1. Instala Podman (paquete de Debian) y descarga la imagen fijada `quay.io/keycloak/keycloak:26.8.2`.
2. Genera un certificado TLS autofirmado para `sso.litoralcafe.mx` (también válido para
   `hq-xal-idp01`, su FQDN interno y su IP de la ficha).
3. Corre Keycloak como servicio `systemd` (`keycloak.service`): HTTPS en el puerto 443,
   interfaz de gestión solo en `127.0.0.1:9000`, base de datos `dev-file` en `/opt/keycloak/data`,
   caché local (un solo nodo), heap de 768 MB.
4. Configura por la API de administración (módulos `community.general.keycloak_*`):
   - realm `litoralcafe`, protegido contra fuerza bruta, política OTP TOTP de 6 dígitos;
   - federación LDAP **solo lectura** con la cuenta `cn=idp,ou=servicios` (mappers de username,
     nombre, apellido, correo y grupos `groupOfNames`);
   - rol de realm `admin`, asignado al grupo **`ti`** (traído del LDAP);
   - flujo de navegador `navegador-litoralcafe`: usuario y contraseña, y **OTP obligatorio si el
     usuario tiene el rol `admin`** (si no lo ha configurado, Keycloak lo obliga antes de entrar);
   - 4 clientes OIDC confidenciales (`portal-trazabilidad`, `tienda`, `monitoreo`, `webmail`) con
     PKCE S256 y **sin direct grant**, para que nadie se salte el MFA con usuario y contraseña.
5. Comprueba que el descubrimiento OIDC responde con el issuer `https://sso.litoralcafe.mx/realms/litoralcafe`.

Lo que consumen los demás servicios está en [`docs/contratos/oidc.md`](../../../docs/contratos/oidc.md).

## Secretos (vault)
| Variable | Uso |
|---|---|
| `vault_idp_admin_password` | Admin de Keycloak (realm master) |
| `vault_ldap_bind_idp_password` | Cuenta `cn=idp,ou=servicios` del LDAP |
| `vault_oidc_<cliente>_secret` | Secreto de cada cliente OIDC (`portal_trazabilidad`, `tienda`, `monitoreo`, `webmail`) |

## Notas
- Una cuenta deshabilitada en el LDAP (`shadowExpire` vencido) no se bloquea sola en Keycloak:
  la federación es de solo lectura y Keycloak no evalúa `shadowExpire`. Para una baja inmediata,
  además de `ldap_usuarios_baja`, deshabilitar el usuario en el realm. Queda como mejora.
- El certificado es autofirmado; en producción se reemplaza por uno emitido para `sso.litoralcafe.mx`.

## Probar
```
make lint
make probar LIMITE=hq-xal-idp01 ENTORNO=dev   # dos veces; la segunda con changed=0
curl -k https://hq-xal-idp01/realms/litoralcafe/.well-known/openid-configuration
```
