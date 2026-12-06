# Registro de datos nuevos · U5 · Identidad (LDAP, Active Directory, IdP)

Dueño: Fátima. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Grupos de planta en AD | `planta-coatepec`, `planta-huatusco`, `planta-cordoba` | Concreta `cn=planta-<sitio>` de la ficha para las tres plantas |
| DN base de AD | `DC=ad,DC=litoralcafe,DC=mx` (OUs `personas/<sitio>`, `grupos`, `servicios` como en LDAP) | Misma estructura que el directorio LDAP para no duplicar criterios |
| DNS del DC (ben-cor-dc01) | Escucha solo en 10.10.49.10; reenviador por omisión 10.0.2.3 (DNS de la NAT de VirtualBox) | Que la zona de AD no publique la IP del adaptador NAT y el DC conserve salida a internet |
| Secretos nuevos en el vault | `vault_ad_password_inicial` (contraseña inicial de usuarios de AD, cambio obligatorio) | La requiere el rol de AD |
| Expiración de temporales en AD | `accountExpires` = 1 de marzo 00:00 de la temporada en curso | Implementa "expiran a fin de febrero" de la ficha |
