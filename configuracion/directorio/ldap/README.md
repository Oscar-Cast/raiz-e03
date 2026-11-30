# Rol `ldap` (U5 · hq-xal-ldap01)

Directorio central **`dc=litoralcafe,dc=mx`** con OpenLDAP (`slapd`) en Debian 13. Es la fuente de
identidad para el IdP, el correo y el portal.

## Qué hace
1. Instala `slapd`, `ldap-utils` y `python3-ldap` con las respuestas de debconf (dominio
   `litoralcafe.mx`, organización y contraseña del admin `cn=admin,dc=litoralcafe,dc=mx`).
2. Comprueba que la contraseña del admin coincide con `vault_ldap_admin_password`; si no, la
   corrige en `olcRootPW` (por `ldapi` con EXTERNAL).
3. Crea el árbol de la ficha (sección 6.5):
   - `ou=personas` con `xalapa`, `coatepec`, `huatusco`, `cordoba`, `itinerantes`, `temporales`
   - `ou=grupos` (`groupOfNames`): `ti`, `calidad-exportacion`, `planta-coatepec`,
     `planta-huatusco`, `planta-cordoba`
   - `ou=servicios` (cuentas de bind de cada aplicación; se agregan con el IdP, #24)
4. Usuarios semilla (`inetOrgPerson` + `shadowAccount`): `rsolis`, `imendoza`, `preyes`, `turibe`,
   con `mail` = `<uid>@litoralcafe.mx`.
5. Cuentas `tmp-*`: `shadowExpire` = 1 de marzo de la temporada, **solo al crear la cuenta**
   (volver a aplicar el rol nunca reactiva una cuenta vencida).
6. Bajas: cada uid en `ldap_usuarios_baja` queda con `shadowExpire: 1` (expirado desde 1970).
7. Comprueba que el árbol responde por LDAP en la IP de la ficha.

## Variables principales
| Variable | Por omisión |
|---|---|
| `ldap_usuarios` | los cuatro jefes de la ficha |
| `ldap_grupos` | cinco grupos con sus miembros (`calidad-exportacion` lleva al admin como marcador) |
| `ldap_usuarios_baja` | `[]` |
| `ldap_expira_temporales` | 1 de marzo de la temporada en curso |

## Notas
- Los usuarios semilla no tienen contraseña: la define el IdP (#24) o el proceso de alta.
- La lectura anónima queda como la deja Debian (sin `userPassword`), porque la prueba de
  aceptación usa `ldapsearch -x`. Restringirla es tarea del IdP, cuando exista su cuenta de bind.
- `shadowExpire` lo respetan PAM/NSS; el IdP debe mapearlo para negar el inicio de sesión.

## Secretos (vault)
`vault_ldap_admin_password` (ya existe desde #6).

## Probar
```
make lint
make probar LIMITE=hq-xal-ldap01 ENTORNO=dev   # dos veces; la segunda con changed=0
ldapsearch -x -H ldap://hq-xal-ldap01 -b dc=litoralcafe,dc=mx uid=rsolis
```
