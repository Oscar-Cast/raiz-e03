# Contrato: directorio LDAP (Fátima)

Directorio central en `hq-xal-ldap01` (rol `ldap`, #23). Sin secretos: las contraseñas de las
cuentas de servicio están en el vault.

| Dato | Valor |
|---|---|
| Servidor | `ldap://hq-xal-ldap01` (10.10.1.12 en `lan`; nombre de Tailscale en `dev`), puerto 389 |
| Cifrado | **StartTLS obligatorio** para autenticarse con contraseña (`-ZZ`, `start_tls: true`); sin él el bind se rechaza con `confidentiality required` |
| Certificado | Autofirmado: `/etc/ldap/tls/ldap.crt` en hq-xal-ldap01 (SAN: `hq-xal-ldap01`, `hq-xal-ldap01.int.litoralcafe.mx`, 10.10.1.12). Copiarlo y usarlo como CA de confianza |
| Base | `dc=litoralcafe,dc=mx` |
| Personas | `ou=personas,dc=litoralcafe,dc=mx` y sus OUs por sitio (`xalapa`, `coatepec`, `huatusco`, `cordoba`, `itinerantes`, `temporales`) |
| Grupos | `ou=grupos,dc=litoralcafe,dc=mx`, `groupOfNames` con `member` = DN del usuario (`cn=sin-miembros,ou=servicios` es un marcador, no una persona) |
| Usuarios | `inetOrgPerson` + `shadowAccount`; login = `uid`; `mail` = `<uid>@litoralcafe.mx` |
| Lectura | Solo autenticada (no hay lectura anónima) |
| Bajas y temporales | El servidor rechaza el bind de bajas (`pwdAccountLockedTime`) y de temporales vencidas (`pwdEndTime`): basta con autenticar al usuario por bind para respetarlo |

## Cuentas de servicio (bind de solo lectura)
| Aplicación | DN | Contraseña en el vault |
|---|---|---|
| IdP (Keycloak) | `cn=idp,ou=servicios,dc=litoralcafe,dc=mx` | `vault_ldap_bind_idp_password` |
| Correo Linux (ben-coa-mail01) | `cn=correo,ou=servicios,dc=litoralcafe,dc=mx` | `vault_ldap_bind_correo_password` |

¿Tu servicio necesita su propia cuenta? Abre un issue "Contrato entre servicios"; se agrega en
`ldap_servicios` del rol `ldap` junto con su clave del vault.
