# Registro de datos nuevos · U6 · Virtualización

Dueño: Abdel. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Hipervisor de hq-xal-hv01 | Proxmox VE 9.3, consola web `https://hq-xal-hv01:8006`, almacenamiento `local` (plantillas) y `local-lvm` (discos) | U6, ver ADR 0005 |
| Contenedor de prueba U6 | `hq-xal-srv01`, LXC vmid 100 en hq-xal-hv01, Debian 13, puente `vmbr0`: DHCP en `dev`, 10.10.1.15/16 fija en `lan` y `final` | Verificación del issue #29; nombre con la función `srv` de la ficha 6.2 |
