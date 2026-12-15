# Registro de datos nuevos · U4 · NAS y respaldos

Dueño: Abdel. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Arreglo del NAS (ben-coa-nas01) | `/dev/md0`, RAID 5 (3 activos + 1 repuesto), ext4 etiqueta `nas`, montado en `/srv/nas` | U4, ver ADR 0004 |
| Recursos SMB del NAS | `coatepec`, `huatusco`, `cordoba` en `/srv/nas/compartidos/`; grupos `planta-<sitio>`, `calidad-exportacion` (lectura), `ti` | Un recurso por planta, grupos con los nombres del directorio (ficha 6.5) |
| Cuenta de Samba de prueba | `nas-prueba` (usuario del sistema sin shell), grupo `planta-coatepec`; clave `vault_nas_prueba_password` | Demostrar el montaje del NAS desde un cliente Linux y uno Windows (`pruebas/nas-montaje.yml`, `pruebas/nas-montaje-windows.ps1`) |
| Respaldos del NAS | rsnapshot en `/srv/nas/respaldos/`: 7 diarios, 4 semanales, 6 mensuales; prueba de restauración los domingos 05:00 | U4: respaldo versionado con restauración comprobada |
| Recurso de respaldos de la base | `respaldos-db` en `/srv/nas/compartidos/respaldos-db` (oculto, SMB 3 con cifrado obligatorio); escribe el grupo `respaldo-db`, `ti` solo lee; se borra lo que tenga más de 14 días (`/etc/tmpfiles.d/nas-recursos-servicio.conf`), las versiones siguen en rsnapshot. Ruta: `//ben-coa-nas01/respaldos-db` (por Tailscale) en **todos** los entornos: nube-db01 está en Azure y no tiene ruta a 10.10.0.0/16 | Destino del respaldo diario de la base de trazabilidad de nube-db01 (#101, ADR 0015) |
| Cuenta de Samba del respaldo | `svc-respaldo-db` (usuario del sistema sin shell), grupo `respaldo-db`; clave `vault_nas_respaldo_db_password` | La usa `raiz-respaldo.sh` de nube-db01 (`trazabilidad_respaldo_nas_usuario`); no entra a ninguna planta (#101) |
