# Registro de datos nuevos · U5 · Identidad (LDAP, Active Directory, IdP)

Dueño: Fátima. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Grupos de planta en AD | `planta-coatepec`, `planta-huatusco`, `planta-cordoba` | Concreta `cn=planta-<sitio>` de la ficha para las tres plantas |
| DN base de AD | `DC=ad,DC=litoralcafe,DC=mx` (OUs `personas/<sitio>`, `grupos`, `servicios` como en LDAP) | Misma estructura que el directorio LDAP para no duplicar criterios |
| DNS del DC (ben-cor-dc01) | Escucha solo en 10.10.49.10; reenviador por omisión 10.0.2.3 (DNS de la NAT de VirtualBox) | Que la zona de AD no publique la IP del adaptador NAT y el DC conserve salida a internet |
| Secretos nuevos en el vault | `vault_ad_password_inicial` (contraseña inicial de usuarios de AD, cambio obligatorio) | La requiere el rol de AD |
| Expiración de temporales en AD | `accountExpires` = 1 de marzo 00:00 de la temporada en curso | Implementa "expiran a fin de febrero" de la ficha |
| Admin del directorio LDAP | `cn=admin,dc=litoralcafe,dc=mx` (contraseña `vault_ldap_admin_password`) | Cuenta administrativa que crea Debian al instalar `slapd` |
| Esquema de personas y grupos en LDAP | Usuarios `inetOrgPerson` + `shadowAccount` con `mail` = `<uid>@litoralcafe.mx`; grupos `groupOfNames` (un grupo sin miembros lleva `cn=sin-miembros,ou=servicios` como marcador) | `groupOfNames` lo entienden el IdP y el correo; `shadowAccount` permite expirar cuentas |
| Esquema de personas y grupos en LDAP | Usuarios `inetOrgPerson` + `shadowAccount` con `mail` = `<uid>@litoralcafe.mx`; grupos `groupOfNames` (un grupo sin miembros lleva a `cn=admin` como marcador) | `groupOfNames` lo entienden el IdP y el correo; `shadowAccount` permite expirar cuentas |
| Expiración en LDAP | `shadowExpire` (días desde 1970): temporales = 1 de marzo de la temporada, solo al crear; bajas = `1` | Implementa "expiran a fin de febrero" y la baja inmediata (U5) |
| IdP (hq-xal-idp01) | Keycloak 26.8.2 en Podman solo en 127.0.0.1:8443; nginx en 443 publica `/realms` y `/resources` (`/admin` y `master` solo desde 10.10.0.0/16, Tailscale y local); certificado autofirmado para `sso.litoralcafe.mx` | Ver ADR 0006 |
| MFA administrativo | Rol de realm `admin` asignado al grupo `ti`; flujo `navegador-litoralcafe` exige OTP (TOTP 6 dígitos) a ese rol | "MFA obligatorio para cuentas administrativas" (ficha 6.5) |
| Cuenta de servicio LDAP del IdP | `cn=idp,ou=servicios,dc=litoralcafe,dc=mx` (solo lectura) | Federación de Keycloak con el directorio |
| Redirect URIs de los clientes OIDC | `https://trazabilidad.litoralcafe.mx/auth/callback`, `https://tienda.litoralcafe.mx/auth/callback`, `https://hq-xal-mon01.int.litoralcafe.mx/oauth2/callback`, `https://mail.litoralcafe.mx/*` (sin correo web todavía); más los de laboratorio | Ver `docs/contratos/oidc.md` |
| Secretos nuevos del IdP | `vault_ldap_bind_idp_password`, `vault_oidc_{portal_trazabilidad,tienda,monitoreo,webmail}_secret` | Bind del IdP al LDAP y secreto de cada cliente OIDC |
| Expiración y bajas en LDAP | Overlay `ppolicy`: temporales con `pwdEndTime` = 1 de marzo de la temporada (solo donde falta); bajas con `pwdAccountLockedTime: 000001010000Z`; `shadowExpire` además para PAM | El servidor rechaza el bind: lo respetan IdP, correo y portal sin pasos manuales (U5) |
| Política de contraseñas LDAP | `cn=politica-contrasenas,ou=servicios,dc=litoralcafe,dc=mx`: bloqueo tras 10 intentos fallidos por 15 min | Default de `ppolicy` |
| Seguridad del LDAP | Sin lectura anónima; StartTLS con certificado `/etc/ldap/tls/ldap.crt` y `olcSecurity: simple_bind=64` | Las contraseñas no viajan en claro |
| Cuenta de servicio LDAP del IdP | `cn=idp,ou=servicios,dc=litoralcafe,dc=mx` (solo lectura); contraseña `vault_ldap_bind_idp_password` | Federación de Keycloak (#24) |
| Cliente de servicio de Ansible en Keycloak | `raiz-ansible` (realm master, client credentials, scope `kc-admin-api`); secreto `vault_idp_ansible_client_secret` | Ansible administra Keycloak sin la contraseña del admin humano |
| Claim de grupos en OIDC | `groups` (sin ruta) en id_token, access_token y userinfo de los 4 clientes | Autorización por grupo en portal y monitoreo |
| Cliente de servicio de las bajas en Keycloak | `raiz-bajas` (realm `litoralcafe`, client credentials, solo `manage-users`); secreto generado en hq-xal-idp01 (`/etc/keycloak/bajas.secreto`) | `bajas-keycloak.timer` cierra cada 2 min las sesiones de las bajas del LDAP (U5) |
| Cuentas de TI del equipo en LDAP | `fpardinas` (Fátima Pardiñas) y `amendez` (Abdel Mendez), `ou=xalapa`, título "Operación de TI (equipo RAÍZ)", grupo `ti`; contraseña con `ldappasswd` (runbook 5b) | Cuentas del equipo para operar el monitoreo (Grafana y Prometheus piden `ti` con OTP) sin usar `rsolis` (#98) |
| Imagen base de ben-cor-dc01 | VM `raiz-base-ws2025-core` (Windows Server 2025 sin escritorio, generalizada con sysprep) con instantánea `base`; la crea `aprovisionamiento/windows/crear-base.ps1 -Tipo core` | Los clones enlazados arrancan en minutos; la ficha no define cómo se crean las VMs (#70) |
| Recursos de ben-cor-dc01 (VirtualBox) | 4 vCPU, 2048 MB de RAM, disco de 32 GB; adaptador 1 NAT con SSH en `127.0.0.1:2241`, adaptador 2 puente con la IP de la ficha | La ficha no fija tamaños; 4 vCPU porque con 2 se colgaba el arranque EFI (#70) |
| Nombres de prueba de las VMs Windows | `ben-hua-dc99` y `ben-hua-mail99` (fuera del inventario), SSH por NAT en `127.0.0.1:2298`; solo con `crear-vm.ps1 -Prueba` | Probar la creación sin tocar las VMs reales ni la tailnet (#70) |
| URL pública del portal en el IdP | `portal-trazabilidad` acepta además `https://<portal_fqdn_publico>` (callback `/auth/callback`, cierre de sesión `/` y origen web) cuando el inventario la define | Inicio de sesión desde la URL pública de Azure (#73, ADR 0014) |
| Cuenta de prueba del SSO | `uprueba` (Usuario Prueba), `ou=xalapa`, sin grupos; contraseña `vault_ldap_usuario_prueba_password` puesta por el rol `ldap` | Evidencia U5: la misma cuenta, creada por código, inicia sesión en el portal de trazabilidad y en la tienda (#77; `idp/verificacion/sso.yml`) |
