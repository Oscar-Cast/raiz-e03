# Rol `nas_raid` (U4 · ben-coa-nas01)

Centraliza en el NAS de BEN-COA los archivos y respaldos de las plantas. Atiende el incidente de
U4 (se perdió el disco externo de respaldos de Huatusco) y deja evidencia de que **RAID no es
respaldo**: el RAID aguanta la falla de un disco; las versiones de rsnapshot permiten recuperar
lo que alguien borró. Decisión completa en [ADR 0004](../../../docs/adr/0004-nas-raid5-respaldos.md).

## Qué hace
1. Instala `mdadm`, `samba`, `rsnapshot`, `rsync` y `acl`.
2. **RAID 5** con mdadm: 3 discos activos + 1 repuesto en caliente (4 discos de 2 GB → 4 GB útiles).
   Antes de crearlo comprueba que los discos estén vacíos y **se detiene si alguno tiene datos**.
   Registra el arreglo en `mdadm.conf` (por UUID) y actualiza el initramfs.
3. ext4 con etiqueta `nas`, montado en `/srv/nas` (`nofail` para que un problema del arreglo no
   impida arrancar la VM).
4. Un recurso SMB por planta (`coatepec`, `huatusco`, `cordoba`) en `/srv/nas/compartidos/`:
   - escribe solo el grupo de la planta (`planta-<sitio>`) y `ti`;
   - `calidad-exportacion` lee las tres (ficha, sección 4), con ACL que heredan los archivos nuevos;
   - SMB3 como mínimo, sin invitados.
5. Respaldos versionados con **rsnapshot** en `/srv/nas/respaldos/`: 7 diarios, 4 semanales y
   6 mensuales, con temporizadores de systemd.
6. **Prueba de restauración automática** cada domingo (`nas-prueba-restauracion`): crea un archivo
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

En otro hipervisor los nombres `by-path` cambian: revisa `ls -l /dev/disk/by-path/` y ajusta
`nas_raid_discos` y `nas_raid_repuestos`.

## Secretos
Ninguno. Las cuentas de usuario para SMB llegarán del directorio (ver "Pendiente").

## Probar
```
make lint
make probar LIMITE=ben-coa-nas01           # dos veces; la segunda con changed=0
ansible-playbook pruebas/nas-restauracion.yml   # respalda, borra, restaura y compara SHA-256
ansible-playbook pruebas/nas-falla-disco.yml    # falla un disco, reconstruye y lo reincorpora
```
(Agrega `-e entorno=dev --vault-password-file .vault_pass` si trabajas por Tailscale.)

## Operación
- Estado del arreglo: `cat /proc/mdstat` o `mdadm --detail /dev/md0`.
- Restaurar un archivo: copiarlo de `/srv/nas/respaldos/<diario|semanal|mensual>.N/localhost/srv/nas/compartidos/<planta>/`.
- Respaldo manual: `systemctl start nas-respaldo-diario`.

## Pendiente (fuera de este rol)
- **Usuarios SMB desde LDAP/AD**: hoy los grupos son locales y nadie tiene contraseña de Samba.
  Hay que acordar con U5 (Fátima) cómo autenticar contra el directorio (contrato entre servicios).
- **Copia fuera del sitio**: los respaldos viven en el mismo arreglo; si se pierde el NAS completo,
  se pierden también. El siguiente paso es replicarlos a la nube (U7).
