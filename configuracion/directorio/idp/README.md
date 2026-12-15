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
8. **Bajas**: `bajas-keycloak.timer` lee del LDAP **cada 2 min** (`idp_bajas_minutos`) las cuentas dadas
   de baja (`pwdAccountLockedTime=000001010000Z`) o vencidas (`pwdEndTime`), las **deshabilita en Keycloak
   y cierra sus sesiones**, sin que nadie corra Ansible. El rol lo aplica también en cada corrida. Una
   sola fuente de verdad: el LDAP, que además ya rechaza su contraseña (ppolicy).
   - Usa el cliente `raiz-bajas`, que solo puede gestionar usuarios de `litoralcafe` (`manage-users`). Su
     secreto se genera en el host (`/etc/keycloak/bajas.secreto`, 0600).
   - Ver qué hizo: `journalctl -u bajas-keycloak`. Aplicar ya: `systemctl start bajas-keycloak`.
9. Respaldo diario de `/opt/keycloak/data` (03:30, 7 días) en `/var/backups/keycloak`.

## Administrar desde la consola
Desde la red interna o Tailscale: `https://sso.litoralcafe.mx/admin/` (resolviendo `sso.litoralcafe.mx` a
hq-xal-idp01). El usuario `admin` configura su OTP en el primer inicio de sesión.

## Variables principales
| Variable | Por omisión |
|---|---|
| `idp_clientes` | los 4 clientes de la ficha |
| `idp_origenes_laboratorio` | Uno o varios orígenes de laboratorio por cliente (texto o lista). Portal y tienda: `http://nube-app01`, y el portal también `https://<portal_fqdn_publico>` si el inventario lo define (#73); monitoreo: `https://hq-xal-mon01`); se le agregan callback, cierre de sesión y origen web (ver `docs/contratos/oidc.md`) |
| `idp_redes_admin` | 127.0.0.1, 10.10.0.0/16, 100.64.0.0/10 |
| `idp_grupo_mfa` / `idp_rol_admin` | `ti` / `admin` |


## Plan B: el cliente de servicio `raiz-ansible` no funciona
Si el rol falla con "El cliente de servicio raiz-ansible no puede usar la API de administración"
(secreto rotado a mano, cliente borrado o sin el scope `kc-admin-api`), se crea un cliente de rescate
temporal y el rol repara `raiz-ansible` con él. El admin humano no sirve para esto: tiene OTP
obligatorio y `admin-cli` no acepta contraseña directa.

En hq-xal-idp01 (Keycloak se detiene un minuto: la base H2 no admite dos procesos):
```
sudo systemctl stop keycloak
read -rs KC_RESCATE_SECRETO && export KC_RESCATE_SECRETO     # inventar uno largo; no se guarda
sudo -E podman run --rm --env-file /etc/keycloak/keycloak.env -e KC_RESCATE_SECRETO \
  -v /opt/keycloak/data:/opt/keycloak/data:Z -v /opt/keycloak/certs:/opt/keycloak/conf/certs:ro,Z \
  quay.io/keycloak/keycloak:26.8.2 bootstrap-admin service \
  --client-id raiz-rescate --client-secret:env KC_RESCATE_SECRETO --no-prompt
sudo systemctl start keycloak
```
Desde el nodo de control (el secreto en un archivo temporal, no en la línea de comandos):
```
umask 077; printf 'idp_rescate_secreto: "%s"\n' '<SECRETO>' > /dev/shm/rescate.yml
ansible-playbook -i inventario/hosts.yml -e entorno=<ENTORNO> --vault-password-file .vault_pass \
  configuracion/site.yml --limit hq-xal-idp01 -e @/dev/shm/rescate.yml
rm -f /dev/shm/rescate.yml
```
El rol vuelve a dar a `raiz-ansible` el secreto del vault, el rol `admin` y el scope `kc-admin-api`,
y **borra `raiz-rescate`**. La siguiente corrida normal ya no lo necesita.
## Secretos (vault)
| Variable | Uso |
|---|---|
| `vault_idp_admin_password` | Admin humano del realm master (solo bootstrap; luego `KC_BOOTSTRAP_*` se quita del entorno) |
| `vault_idp_ansible_client_secret` | Cliente de servicio de Ansible |
| `vault_ldap_bind_idp_password` | Cuenta `cn=idp,ou=servicios` del LDAP |
| `vault_oidc_<cliente>_secret` | Secreto de cada cliente OIDC |
| `vault_ldap_usuario_prueba_password` | Cuenta de prueba `uprueba` (la pone el rol `ldap`; la usa la verificación del SSO) |

## Probar
```
make lint
make probar LIMITE=hq-xal-ldap01,hq-xal-idp01 ENTORNO=dev   # dos veces; la segunda con changed=0
curl -k --resolve sso.litoralcafe.mx:443:<ip de hq-xal-idp01> \
  https://sso.litoralcafe.mx/realms/litoralcafe/.well-known/openid-configuration
```

**SSO de punta a punta (#77):** `verificacion/sso.yml` inicia sesión con `uprueba` en el portal de
trazabilidad y en la tienda (dos clientes OIDC), siguiendo el formulario de Keycloak y validando su
certificado con la CA copiada de idp01. Corre en el nodo de control:
```
ansible-playbook -i inventario/hosts.yml -e entorno=dev --vault-password-file .vault_pass \
  configuracion/directorio/idp/verificacion/sso.yml
```
Sigue el formato de `pruebas/verificaciones/` (`verificar_todo`, `verificacion_fallas`) para que
`pruebas/verificar.yml` la importe. Varios intentos fallidos seguidos bloquean la cuenta en Keycloak
unos minutos (protección contra fuerza bruta): si falla justo después de otra falla, espera y repite.
