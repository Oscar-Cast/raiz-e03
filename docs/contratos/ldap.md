# Contrato: directorio LDAP (Fátima)

Directorio central en `hq-xal-ldap01` (rol `ldap`, #23). Sin secretos: las contraseñas de las
cuentas de servicio están en el vault.

| Dato | Valor |
|---|---|
| Servidor | `ldap://hq-xal-ldap01` (10.10.1.12 en `lan`; nombre de Tailscale en `dev`), puerto 389 |
| Base | `dc=litoralcafe,dc=mx` |
| Personas | `ou=personas,dc=litoralcafe,dc=mx` y sus OUs por sitio (`xalapa`, `coatepec`, `huatusco`, `cordoba`, `itinerantes`, `temporales`) |
| Grupos | `ou=grupos,dc=litoralcafe,dc=mx`, `groupOfNames` con `member` = DN del usuario |
| Usuarios | `inetOrgPerson` + `shadowAccount`; login = `uid`; `mail` = `<uid>@litoralcafe.mx` |
| Cuenta expirada | `shadowExpire` (días desde 1970) en el pasado: temporales al terminar la cosecha, bajas con `1` |
| Lectura anónima | Permitida (sin `userPassword`), como la deja Debian |

## Cuentas de servicio (bind de solo lectura)
| Aplicación | DN | Contraseña en el vault |
|---|---|---|
| IdP (Keycloak) | `cn=idp,ou=servicios,dc=litoralcafe,dc=mx` | `vault_ldap_bind_idp_password` |

¿Tu servicio necesita su propia cuenta? Abre un issue "Contrato entre servicios"; se agrega en
`ldap_servicios` del rol `ldap` junto con su clave del vault.
