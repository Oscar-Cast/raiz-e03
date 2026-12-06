# Registro de datos nuevos · U3 · Correo (Linux y Windows)

Dueño: Fátima. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Secretos nuevos en el vault | `vault_correo_hmail_admin_password` y `vault_correo_dkim_privada` (los usa el rol `correo_windows`, #10) | Las requiere el rol de correo Windows |
| Cuenta LDAP del correo Linux | `cn=correo,ou=servicios,dc=litoralcafe,dc=mx` (contraseña `vault_ldap_bind_correo_password`) | U3, buzones y listas desde el LDAP (ADR 0007) |
| Buzones del correo Linux | Maildir en `/var/vmail/<dominio>/<usuario>`, usuario `vmail` (uid/gid 5000) | U3, ben-coa-mail01 |
| Listas de correo | Cada grupo de `ou=grupos` es `<grupo>@litoralcafe.mx` (`ti@` = grupo `ti`) | U3, ver `docs/contratos/correo.md` |
| DNS de laboratorio del correo | unbound local en ben-coa-mail01 (`correo_linux_dns_lab`, apagado en `final`) | litoralcafe.mx no existe en internet (ADR 0007) |
| Receptor de prueba del correo | `10.10.17.11:2525`, dominio `prueba.lab.litoralcafe.mx`, buzón `/var/mail/receptor-lab` (`correo_linux_receptor_lab`, apagado en `final`) | Simula al cliente europeo para verificar SPF/DKIM/DMARC (ADR 0007) |
