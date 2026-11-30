# ADR 0004 — NAS de BEN-COA: RAID 5 con repuesto en caliente y respaldos versionados

- Estado: propuesto
- Fecha: 2026-11-30
- Autor: Abdel

## Contexto
U4: Huatusco perdió el disco externo donde copiaba sus respaldos "cada que alguien se acuerda";
no había RAID, NAS ni pruebas de restauración (ficha, sección 5). La Dirección decide centralizar
en un NAS con RAID en BEN-COA (`ben-coa-nas01`, Debian 13, VM con 4 discos virtuales de 2 GB).
El Sr. Iván Mendoza cree que "con RAID ya hay respaldo": el diseño tiene que demostrar lo contrario.

## Decisión
1. **RAID 5 por software (mdadm)** con 3 discos activos y **1 repuesto en caliente**. Capacidad
   útil: 4 GB. Si un disco falla, mdadm reconstruye solo sobre el repuesto; nadie tiene que ir a la
   planta en plena cosecha.
2. **Recursos SMB por planta** con grupos que se llaman igual que en el directorio
   (`planta-<sitio>`, `calidad-exportacion` de solo lectura, `ti`), para conectarlos a LDAP/AD
   sin renombrar nada.
3. **Respaldos versionados con rsnapshot** (instantáneas con enlaces duros): 7 diarias,
   4 semanales y 6 mensuales. Protegen contra lo que el RAID no cubre: un archivo borrado o
   dañado por error se recupera de una versión anterior.
4. **Prueba de restauración automática semanal**: crea un archivo, lo respalda, lo borra, lo
   restaura y compara el SHA-256. Un respaldo que nunca se ha restaurado no cuenta como respaldo.

## Alternativas consideradas
- **RAID 6 (4 discos)**: aguanta dos fallas con la misma capacidad (4 GB), pero sin repuesto la
  reconstrucción espera a que alguien cambie el disco. Con discos de 2 GB la reconstrucción tarda
  segundos, así que el riesgo de una segunda falla durante ella es bajo; preferimos la
  recuperación automática.
- **RAID 10 (4 discos)**: mismo espacio, mejor escritura, pero tampoco reconstruye solo.
- **RAID 1 + respaldo aparte**: 2 GB útiles; desperdicia la mitad del laboratorio.
- **ZFS/Btrfs con instantáneas**: muy buenos, pero ZFS no viene en Debian main (licencia) y Btrfs
  RAID 5/6 sigue sin recomendarse. mdadm + ext4 es lo que cualquier técnico de la empresa entiende.
- **restic/Borg**: cifran y deduplican, pero piden una contraseña más en el vault. rsnapshot deja
  archivos normales que se restauran con `cp`.

## Consecuencias
- **Costo**: $0 en licencias; todo es software de Debian. En hardware real: 4 discos y una
  máquina modesta.
- **Quién más lo entiende**: mdadm, Samba y rsnapshot son estándar en Linux; el README del rol
  explica cómo revisar el arreglo y restaurar un archivo con `cp`.
- **Qué le decimos al auditor**: el arreglo resiste la falla de un disco (simulacro en
  `pruebas/nas-falla-disco.yml`) y cada semana se demuestra que un respaldo se restaura idéntico
  (bitácora `/var/log/nas-prueba-restauracion.log`).
- **Riesgo que queda**: respaldos y datos viven en el mismo arreglo. Si se pierde el NAS completo
  (incendio, robo, ransomware con acceso de root), se pierde todo. Falta una copia fuera del
  sitio (siguiente paso, con U7 · nube).
- **Dependencia**: los usuarios de SMB deben venir del directorio (U5). Mientras tanto los
  recursos existen pero nadie se autentica.
