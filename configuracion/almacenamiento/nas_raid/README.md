# Rol `nas_raid` (U4 · ben-coa-nas01)

Centraliza en el NAS de BEN-COA los archivos y respaldos de las plantas. Atiende el incidente de
U4 (se perdió el disco externo de respaldos de Huatusco) y deja evidencia de que **RAID no es
respaldo**: el RAID aguanta la falla de un disco; las versiones de rsnapshot permiten recuperar
lo que alguien borró. Decisión completa en [ADR 0004](../../../docs/adr/0004-nas-raid5-respaldos.md).

## Qué hace
1. Instala `mdadm`, `samba`, `smbclient`, `rsnapshot`, `rsync` y `acl`.
2. **RAID 5** con mdadm: 3 discos activos + 1 repuesto en caliente (4 discos de 2 GB → 4 GB útiles).
   Antes de crearlo comprueba que los discos estén vacíos y **se detiene si alguno tiene datos**.
   Registra el arreglo en `mdadm.conf` (por UUID) y actualiza el initramfs.
3. ext4 con etiqueta `nas`, montado en `/srv/nas` (`nofail` para que un problema del arreglo no
   impida arrancar la VM).
4. Un recurso SMB por planta (`coatepec`, `huatusco`, `cordoba`) en `/srv/nas/compartidos/`:
   - escribe solo el grupo de la planta (`planta-<sitio>`) y `ti`;
   - `calidad-exportacion` lee las tres (ficha, sección 4), con ACL que heredan los archivos nuevos;
   - SMB3 como mínimo, sin invitados.
   - **Recursos de servicio** (`nas_recursos_servicio`), hoy `respaldos-db` para el respaldo diario
     de la base de trazabilidad (nube-db01, #101): oculto, SMB 3 con **cifrado obligatorio**,
     escribe solo su grupo (`respaldo-db`), `ti` solo lee (ACL heredada, para restaurar) y nadie
     más entra. Está dentro de `compartidos/`, así que rsnapshot lo versiona; lo que pase de
     `dias` (14) se borra del recurso con `systemd-tmpfiles` (`/etc/tmpfiles.d/nas-recursos-servicio.conf`,
     por fecha de modificación) y sigue en los respaldos.
5. **Cuentas de Samba locales** (`nas_usuarios_smb`): usuario del sistema sin shell ni inicio de
   sesión, en los grupos de sus recursos, con contraseña de Samba del vault. La compara iniciando
   sesión con `smbclient` y solo la cambia si no coincide (idempotente; un cambio en el vault se
   aplica en la siguiente corrida). Hoy: `nas-prueba` en `planta-coatepec` y `svc-respaldo-db` en
   `respaldo-db`.
6. Respaldos versionados con **rsnapshot** en `/srv/nas/respaldos/`: 7 diarios, 4 semanales y
   6 mensuales, con temporizadores de systemd.
7. **Prueba de restauración automática** cada domingo (`nas-prueba-restauracion`): crea un archivo
   testigo en el recurso de Huatusco, lo respalda, lo borra, lo restaura y compara el SHA-256.
   Bitácora en `/var/log/nas-prueba-restauracion.log`.

## Variables principales
| Variable | Por omisión |
|---|---|
| `nas_raid_discos` / `nas_raid_repuestos` | discos SCSI 1–3 / 4 de VMware, por `/dev/disk/by-path` |
| `nas_raid_nivel` | `5` |
| `nas_raid_montaje` | `/srv/nas` |
| `nas_compartidos` | coatepec, huatusco, cordoba con su grupo `planta-*` |
| `nas_grupo_lectura` / `nas_grupo_admin` | `calidad-exportacion` / `ti` |
| `nas_respaldo_retencion` | diario 7 · semanal 4 · mensual 6 |
| `nas_prueba_recurso` | `huatusco` |
| `nas_recursos_servicio` | `respaldos-db` (grupo `respaldo-db`, 14 días) |
| `nas_usuarios_smb` | `nas-prueba` (grupo `planta-coatepec`, clave `vault_nas_prueba_password`); `svc-respaldo-db` (grupo `respaldo-db`, clave `vault_nas_respaldo_db_password`) |

En otro hipervisor los nombres `by-path` cambian: revisa `ls -l /dev/disk/by-path/` y ajusta
`nas_raid_discos` y `nas_raid_repuestos`.

## Secretos
`vault_nas_prueba_password` y `vault_nas_respaldo_db_password`: contraseñas de Samba de `nas-prueba`
y de `svc-respaldo-db`. Nunca se imprimen: las tareas que
la usan llevan `no_log` y la pasan por stdin (`stdin:` del módulo), nunca en la línea de comandos ni
con `environment:`, que Ansible pone como prefijo del comando remoto (visible en `ps` y en el
journal de sudo del NAS).

## Cuentas: locales y no del directorio
Las cuentas de Samba son locales del NAS. Autenticar contra LDAP o AD (`ldapsam` o unir el NAS al
dominio con winbind) obligaría al NAS a depender de hq-xal-ldap01 o de ben-cor-dc01, que están en
otros sitios y en otras laptops. Una falla de esos equipos, o del enlace, dejaría a Coatepec sin
archivos. Los grupos ya se llaman como en el directorio (ficha 6.5), así que migrar después solo
cambia de dónde salen los usuarios, no los permisos.

## Probar
```
make lint
make probar LIMITE=ben-coa-nas01           # dos veces; la segunda con changed=0
ansible-playbook pruebas/nas-restauracion.yml   # respalda, borra, restaura y compara SHA-256
ansible-playbook pruebas/nas-falla-disco.yml    # falla un disco, reconstruye y lo reincorpora
ansible-playbook pruebas/nas-montaje.yml        # cliente Linux (ben-coa-srv01) monta, escribe y lee
```
Cliente Windows (laptop del equipo o VM Windows), con la clave en `$env:NAS_CLAVE` o pedida sin eco:
```
.\pruebas\nas-montaje-windows.ps1                       # con MagicDNS
.\pruebas\nas-montaje-windows.ps1 -Servidor <ip>        # VM Windows sin DNS de Tailscale
.\pruebas\nas-montaje-windows.ps1 -Servidor 10.10.17.12 # entorno lan: ip_ficha del NAS
```
En `lan` el nombre `ben-coa-nas01` no resuelve (solo existe en MagicDNS): pasa siempre `-Servidor`
con la `ip_ficha` del NAS (`inventario/hosts.yml`).
Las dos pruebas montan `coatepec` como `nas-prueba`, escriben y leen un archivo, comprueban que
`huatusco` se niega y dejan todo como estaba.
(Agrega `-e entorno=dev --vault-password-file .vault_pass` si trabajas por Tailscale.)

## Operación
- Estado del arreglo: `cat /proc/mdstat` o `mdadm --detail /dev/md0`.
- Restaurar un archivo: copiarlo de `/srv/nas/respaldos/<diario|semanal|mensual>.N/localhost/srv/nas/compartidos/<planta>/`.
- Respaldo manual: `systemctl start nas-respaldo-diario`.
- Respaldos de la base: `ls -l /srv/nas/compartidos/respaldos-db/`; para restaurar, copiar el dump a
  nube-db01 (TI lee el recurso). Los de más de 14 días están en `/srv/nas/respaldos/*/localhost/srv/nas/compartidos/respaldos-db/`.

## Pendiente (fuera de este rol)
- **Personas reales en Samba**: hoy solo existe la cuenta de prueba. Agregar a las personas de cada
  planta es sumar filas a `nas_usuarios_smb` (con su clave en el vault); ver "Cuentas" para el
  directorio.
- **Copia fuera del sitio**: los respaldos viven en el mismo arreglo; si se pierde el NAS completo,
  se pierden también. El siguiente paso es replicarlos a la nube (U7).
