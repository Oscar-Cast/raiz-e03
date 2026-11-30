# Registro de datos nuevos (regla "Registrar lo nuevo" de la ficha)

Todo nombre, IP o dato técnico que no estaba en la Ficha Maestra v2.0 se anota aquí en el
mismo PR que lo introduce.

## IPs fijas asignadas (rango .10–.49 de servidores)

| Host | IP | Sitio | Unidad | Responsable |
|---|---|---|---|---|
| hq-xal-ctl01 | 10.10.1.10 | HQ-XAL | U2/U8 | orquestador |
| hq-xal-mon01 | 10.10.1.11 | HQ-XAL | U1 | Abdel |
| hq-xal-ldap01 | 10.10.1.12 | HQ-XAL | U5 | Fátima |
| hq-xal-idp01 | 10.10.1.13 | HQ-XAL | U5 | Fátima |
| hq-xal-hv01 | 10.10.1.14 | HQ-XAL | U6 | Abdel |
| ben-coa-srv01 | 10.10.17.10 | BEN-COA | heredado | Abdel |
| ben-coa-mail01 | 10.10.17.11 | BEN-COA | U3 | Fátima |
| ben-coa-nas01 | 10.10.17.12 | BEN-COA | U4 | Abdel |
| ben-cor-dc01 | 10.10.49.10 | BEN-COR | U5 | Fátima |
| ben-cor-mail01 | 10.10.49.11 | BEN-COR | U3 | Fátima |
| nube-app01 | 10.20.1.10 | NUBE | U7 | orquestador |
| nube-db01 | 10.20.2.10 | NUBE | U7 | orquestador |

## Otros datos

| Dato | Valor | Motivo |
|---|---|---|
| Usuario de automatización | `ansible` (Linux y Windows) | Cuenta técnica para Ansible por SSH |
| Red de interconexión de laboratorio | Tailscale, etiqueta `tag:raiz` | VMs repartidas en tres laptops (ver ADR 0001) |
| Servidor de correo Windows | hMailServer 5.7.2 en ben-cor-mail01; puertos 25, 587 y 143 | Ver ADR 0003 |
| Políticas de correo de litoralcafe.mx | SPF `v=spf1 mx -all`; DMARC `p=quarantine`, informes a `dmarc@litoralcafe.mx`; DKIM RSA 2048 SHA-256 | Que el correo de la empresa no caiga en spam (U3) |
| Secretos nuevos de correo | `vault_correo_hmail_admin_password`, `vault_correo_dkim_privada` | Administración de hMailServer y firma DKIM reproducible al reconstruir |
| Grupos de planta en AD | `planta-coatepec`, `planta-huatusco`, `planta-cordoba` | Concreta `cn=planta-<sitio>` de la ficha para las tres plantas |
| DN base de AD | `DC=ad,DC=litoralcafe,DC=mx` (OUs `personas/<sitio>`, `grupos`, `servicios` como en LDAP) | Misma estructura que el directorio LDAP para no duplicar criterios |
| DNS del DC (ben-cor-dc01) | Escucha solo en 10.10.49.10; reenviador por omisión 10.0.2.3 (DNS de la NAT de VirtualBox) | Que la zona de AD no publique la IP del adaptador NAT y el DC conserve salida a internet |
| Secretos nuevos en el vault | `vault_win_ansible_password` (usuario local `ansible` de las VMs Windows), `vault_ad_password_inicial` (contraseña inicial de usuarios de AD, cambio obligatorio), `vault_correo_hmail_admin_password` y `vault_correo_dkim_privada` (los usa el rol `correo_windows`, #10) | ARRANQUE.md pide guardar la contraseña de `ansible` en el vault; las demás las requieren los roles de AD y correo |
| Expiración de temporales en AD | `accountExpires` = 1 de marzo 00:00 de la temporada en curso | Implementa "expiran a fin de febrero" de la ficha |
