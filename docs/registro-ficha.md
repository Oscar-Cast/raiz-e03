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
| Arreglo del NAS (ben-coa-nas01) | `/dev/md0`, RAID 5 (3 activos + 1 repuesto), ext4 etiqueta `nas`, montado en `/srv/nas` | U4, ver ADR 0004 |
| Recursos SMB del NAS | `coatepec`, `huatusco`, `cordoba` en `/srv/nas/compartidos/`; grupos `planta-<sitio>`, `calidad-exportacion` (lectura), `ti` | Un recurso por planta, grupos con los nombres del directorio (ficha 6.5) |
| Respaldos del NAS | rsnapshot en `/srv/nas/respaldos/`: 7 diarios, 4 semanales, 6 mensuales; prueba de restauración los domingos 05:00 | U4: respaldo versionado con restauración comprobada |
| Base de datos del portal | PostgreSQL 17 en nube-db01: base `trazabilidad`, usuario `portal` (`vault_db_password`), solo `hostssl` desde el grupo `app` | Rol `trazabilidad_db` (U7) |
| Portal y tienda | Contenedor `raiz/portal:local` en nube-app01, puerto 80; rutas `/trazabilidad`, `/api/lotes/<código>`, `/tienda`, `/salud` | Rol `portal` (U7); solo por Tailscale (ADR 0002) |
| Códigos de lote | `LC-<SITIO>-<AAAA>-<nnn>` (p. ej. `LC-HUA-2026-001`) | Formato de los datos de demostración del portal |
