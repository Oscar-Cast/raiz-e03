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
| hq-xal-srv01 | 10.10.1.15 (reservada; en `dev` usa DHCP) | HQ-XAL | U6 | Abdel |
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
| Arreglo del NAS (ben-coa-nas01) | `/dev/md0`, RAID 5 (3 activos + 1 repuesto), ext4 etiqueta `nas`, montado en `/srv/nas` | U4, ver ADR 0004 |
| Recursos SMB del NAS | `coatepec`, `huatusco`, `cordoba` en `/srv/nas/compartidos/`; grupos `planta-<sitio>`, `calidad-exportacion` (lectura), `ti` | Un recurso por planta, grupos con los nombres del directorio (ficha 6.5) |
| Respaldos del NAS | rsnapshot en `/srv/nas/respaldos/`: 7 diarios, 4 semanales, 6 mensuales; prueba de restauración los domingos 05:00 | U4: respaldo versionado con restauración comprobada |
| VMs Windows de BEN-COR (VirtualBox 7.2 sobre Hyper-V) | ben-cor-dc01: 4 vCPU, 2 GB RAM, disco dinámico 32 GB, Server Core · ben-cor-mail01: 4 vCPU, 3 GB RAM, disco dinámico 40 GB, con escritorio · SATA con caché de E/S del host activada | La laptop anfitriona tiene 16 GB de RAM y poco disco; con 2 vCPU el firmware EFI se cuelga en esta laptop, y sin caché de E/S la instalación se traba |
| Nombres de adaptadores en VMs Windows | `Puente-ficha` (IP de la ficha /16) y `NAT-internet` (solo internet, no se registra en DNS) | Identificar sin ambigüedad qué NIC usa cada servicio |
| LAN física de las laptops | 192.168.100.0/24; cada laptop tiene ruta `10.10.0.0/16` en enlace por su Wi-Fi y cada VM ruta `192.168.100.0/24` en enlace por `Puente-ficha` | Las laptops y sus VMs se alcanzan en modo `lan` sin IPs secundarias en el Wi-Fi |
| Grupos de planta en AD | `planta-coatepec`, `planta-huatusco`, `planta-cordoba` | Concreta `cn=planta-<sitio>` de la ficha para las tres plantas |
| DN base de AD | `DC=ad,DC=litoralcafe,DC=mx` (OUs `personas/<sitio>`, `grupos`, `servicios` como en LDAP) | Misma estructura que el directorio LDAP para no duplicar criterios |
| DNS del DC (ben-cor-dc01) | Escucha solo en 10.10.49.10; reenviador por omisión 10.0.2.3 (DNS de la NAT de VirtualBox) | Que la zona de AD no publique la IP del adaptador NAT y el DC conserve salida a internet |
| Secretos nuevos en el vault | `vault_win_ansible_password` (usuario local `ansible` de las VMs Windows), `vault_ad_password_inicial` (contraseña inicial de usuarios de AD, cambio obligatorio), `vault_correo_hmail_admin_password` y `vault_correo_dkim_privada` (los usa el rol `correo_windows`, #10) | ARRANQUE.md pide guardar la contraseña de `ansible` en el vault; las demás las requieren los roles de AD y correo |
| Expiración de temporales en AD | `accountExpires` = 1 de marzo 00:00 de la temporada en curso | Implementa "expiran a fin de febrero" de la ficha |
| Hipervisor de hq-xal-hv01 | Proxmox VE 9.3, consola web `https://hq-xal-hv01:8006`, almacenamiento `local` (plantillas) y `local-lvm` (discos) | U6, ver ADR 0005 |
| Contenedor de prueba U6 | `hq-xal-srv01`, LXC vmid 100 en hq-xal-hv01, Debian 13, puente `vmbr0`: DHCP en `dev`, 10.10.1.15/16 fija en `lan` y `final` | Verificación del issue #29; nombre con la función `srv` de la ficha 6.2 |
| Base de datos del portal | PostgreSQL 17 en nube-db01: base `trazabilidad`, usuario `portal` (`vault_db_password`), solo `hostssl` desde el grupo `app` | Rol `trazabilidad_db` (U7) |
| Portal y tienda | Contenedor `raiz/portal:local` en nube-app01, puerto 80; rutas `/trazabilidad`, `/api/lotes/<código>`, `/tienda`, `/salud` | Rol `portal` (U7); solo por Tailscale (ADR 0002) |
| Códigos de lote | `LC-<SITIO>-<AAAA>-<nnn>` (p. ej. `LC-HUA-2026-001`) | Formato de los datos de demostración del portal |
| Proveedor de nube | Azure for Students, región `northcentralus` | Ficha 6.6 deja el proveedor libre (ver ADR 0002) |
| Grupo de recursos | `raiz-e03-nube-rg` | Contenedor de todos los recursos NUBE |
| Red virtual | `raiz-e03-nube-vnet` (10.20.0.0/16); subredes `raiz-e03-nube-snet-{app,datos,gestion}` | Ficha 6.3 |
| Grupo de seguridad de red | `raiz-e03-nube-nsg` (solo reglas por omisión) | Sin entrada desde internet; se administra por Tailscale |
| Recursos de VM | `raiz-e03-nube-app01`, `raiz-e03-nube-db01` (hostname `nube-app01`, `nube-db01`) | Ficha 6.6 (nombres) y 6.2 (hosts) |
| Tamaño de VM de nube | `Standard_B2ats_v2` | El único x86 económico disponible en la suscripción (ADR 0002) |
| Monitoreo en hq-xal-mon01 | Prometheus `:9090`, Alertmanager `:9093`, blackbox `:9115`; agente `node_exporter` `:9100/tcp` en todos los Linux | U1, ver ADR 0008 y `docs/contratos/monitoreo.md` |
| Correo de alertas | De `monitoreo@litoralcafe.mx` a `ti@litoralcafe.mx` por SMTP 25 | U1: las alertas llegan al área de TI (buzón a cargo de U3) |
| Admin del directorio LDAP | `cn=admin,dc=litoralcafe,dc=mx` (contraseña `vault_ldap_admin_password`) | Cuenta administrativa que crea Debian al instalar `slapd` |
| Esquema de personas y grupos en LDAP | Usuarios `inetOrgPerson` + `shadowAccount` con `mail` = `<uid>@litoralcafe.mx`; grupos `groupOfNames` (un grupo sin miembros lleva `cn=sin-miembros,ou=servicios` como marcador) | `groupOfNames` lo entienden el IdP y el correo; `shadowAccount` permite expirar cuentas |
| Esquema de personas y grupos en LDAP | Usuarios `inetOrgPerson` + `shadowAccount` con `mail` = `<uid>@litoralcafe.mx`; grupos `groupOfNames` (un grupo sin miembros lleva a `cn=admin` como marcador) | `groupOfNames` lo entienden el IdP y el correo; `shadowAccount` permite expirar cuentas |
| Expiración en LDAP | `shadowExpire` (días desde 1970): temporales = 1 de marzo de la temporada, solo al crear; bajas = `1` | Implementa "expiran a fin de febrero" y la baja inmediata (U5) |
| IdP (hq-xal-idp01) | Keycloak 26.8.2 en Podman solo en 127.0.0.1:8443; nginx en 443 publica `/realms` y `/resources` (`/admin` y `master` solo desde 10.10.0.0/16, Tailscale y local); certificado autofirmado para `sso.litoralcafe.mx` | Ver ADR 0006 |
| MFA administrativo | Rol de realm `admin` asignado al grupo `ti`; flujo `navegador-litoralcafe` exige OTP (TOTP 6 dígitos) a ese rol | "MFA obligatorio para cuentas administrativas" (ficha 6.5) |
| Cuenta de servicio LDAP del IdP | `cn=idp,ou=servicios,dc=litoralcafe,dc=mx` (solo lectura) | Federación de Keycloak con el directorio |
| Redirect URIs de los clientes OIDC | `https://trazabilidad.litoralcafe.mx/*`, `https://tienda.litoralcafe.mx/*`, `https://hq-xal-mon01.int.litoralcafe.mx/*`, `https://mail.litoralcafe.mx/*` | Ver `docs/contratos/oidc.md` |
| Secretos nuevos del IdP | `vault_ldap_bind_idp_password`, `vault_oidc_{portal_trazabilidad,tienda,monitoreo,webmail}_secret` | Bind del IdP al LDAP y secreto de cada cliente OIDC |
| Expiración y bajas en LDAP | Overlay `ppolicy`: temporales con `pwdEndTime` = 1 de marzo de la temporada (solo donde falta); bajas con `pwdAccountLockedTime: 000001010000Z`; `shadowExpire` además para PAM | El servidor rechaza el bind: lo respetan IdP, correo y portal sin pasos manuales (U5) |
| Política de contraseñas LDAP | `cn=politica-contrasenas,ou=servicios,dc=litoralcafe,dc=mx`: bloqueo tras 10 intentos fallidos por 15 min | Default de `ppolicy` |
| Seguridad del LDAP | Sin lectura anónima; StartTLS con certificado `/etc/ldap/tls/ldap.crt` y `olcSecurity: simple_bind=64` | Las contraseñas no viajan en claro |
| Cuenta de servicio LDAP del IdP | `cn=idp,ou=servicios,dc=litoralcafe,dc=mx` (solo lectura); contraseña `vault_ldap_bind_idp_password` | Federación de Keycloak (#24) |
| Cliente de servicio de Ansible en Keycloak | `raiz-ansible` (realm master, client credentials, scope `kc-admin-api`); secreto `vault_idp_ansible_client_secret` | Ansible administra Keycloak sin la contraseña del admin humano |
| Claim de grupos en OIDC | `groups` (sin ruta) en id_token, access_token y userinfo de los 4 clientes | Autorización por grupo en portal y monitoreo |
| Pruebas de carga | Umbrales p95: portal 1 s, NAS 50 ms por bloque de 64 KiB, AD 500 ms; ≤ 1 % de errores. Resultados en `docs/pruebas-carga/`; archivos temporales en `/srv/nas/.carga-u2` (se borran al terminar) | U2, ver ADR 0009 |
