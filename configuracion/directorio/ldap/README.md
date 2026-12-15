# Rol `ldap` (U5 · hq-xal-ldap01)

Directorio central **`dc=litoralcafe,dc=mx`** con OpenLDAP (`slapd`) en Debian 13. Es la fuente de
identidad para el IdP, el correo y el portal. Lo que consumen los demás está en
[`docs/contratos/ldap.md`](../../../docs/contratos/ldap.md).

## Qué hace
1. Instala `slapd`, `ldap-utils` y `python3-ldap` con las respuestas de debconf (dominio
   `litoralcafe.mx`, organización y contraseña del admin `cn=admin,dc=litoralcafe,dc=mx`); si la
   contraseña del admin no coincide con el vault, la corrige en `olcRootPW`.
2. Configura `slapd` (`cn=config`, como root por `ldapi` con SASL EXTERNAL):
   - **ACL**: root administra; **sin lectura anónima** (solo cuentas autenticadas leen);
     `userPassword` solo sirve para autenticarse o para su dueño.
   - **ppolicy**: política `cn=politica-contrasenas,ou=servicios` (bloqueo tras 10 intentos
     fallidos, 15 min). Rechaza el bind de bajas (`pwdAccountLockedTime`) y de temporales vencidas
     (`pwdEndTime`), sin importar qué servicio lo intente.
   - **StartTLS** con certificado propio (`/etc/ldap/tls/ldap.crt`) y `olcSecurity: simple_bind=64`:
     un bind con contraseña sin cifrado se rechaza (`confidentiality required`).
3. Crea el árbol de la ficha (6.5): `ou=personas/{xalapa,coatepec,huatusco,cordoba,itinerantes,
   temporales}`, `ou=grupos` (`groupOfNames`: `ti`, `calidad-exportacion`, `planta-<sitio>`),
   `ou=servicios`.
4. Usuarios semilla (`inetOrgPerson` + `shadowAccount`): `rsolis`, `imendoza`, `preyes`, `turibe`.
   Más las cuentas de TI del equipo (`fpardinas`, `amendez`, grupo `ti`) para operar Grafana y Prometheus.
   Y la cuenta de prueba del SSO `uprueba` (#77), fuera de `ti` (sin OTP). Una persona con `password_var`
   recibe su contraseña del vault como las cuentas de servicio: se comprueba con `ldapwhoami` y solo se
   fija si no entra (idempotente). Las demás personas siguen con `ldappasswd` a mano (runbook, 5b).
5. Cuentas de servicio de solo lectura en `ou=servicios` (`cn=idp`), con la contraseña del vault
   fijada por root con un archivo temporal que se borra siempre.
6. Temporales `tmp-*`: `pwdEndTime` (y `shadowExpire` para PAM) al 1 de marzo de la temporada. Se
   busca como root cada `tmp-` **sin** `pwdEndTime` y solo a esas se les escribe: una cuenta ya
   fechada nunca se reescribe, aunque una corrida se haya cortado.
7. Bajas (`ldap_usuarios_baja`): `pwdAccountLockedTime: 000001010000Z` (bloqueo permanente).
8. Comprueba un bind con StartTLS en la IP de la ficha.

## Variables principales
| Variable | Por omisión |
|---|---|
| `ldap_usuarios` | los cuatro jefes de la ficha, las cuentas de TI del equipo (`fpardinas`, `amendez`) y la cuenta de prueba `uprueba` (`password_var: vault_ldap_usuario_prueba_password`) |
| `ldap_grupos` | cinco grupos; `calidad-exportacion` lleva `cn=sin-miembros,ou=servicios` como marcador |
| `ldap_servicios` | `idp` (Keycloak) |
| `ldap_usuarios_baja` | `[]` |
| `ldap_expira_temporales` | 1 de marzo de la temporada en curso |

## Secretos (vault)
`vault_ldap_admin_password`, `vault_ldap_bind_idp_password`.

## Probar
```
make lint
make probar LIMITE=hq-xal-ldap01 ENTORNO=dev   # dos veces; la segunda con changed=0
# con el certificado del servidor como CA (ver el contrato):
LDAPTLS_CACERT=ldap.crt ldapsearch -ZZ -x -H ldap://hq-xal-ldap01 -D cn=idp,ou=servicios,dc=litoralcafe,dc=mx -W -b dc=litoralcafe,dc=mx uid=rsolis
```
