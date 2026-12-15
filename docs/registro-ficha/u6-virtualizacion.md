# Registro de datos nuevos · U6 · Virtualización

Dueño: Abdel. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Hipervisor de hq-xal-hv01 | Proxmox VE 9.3, consola web `https://hq-xal-hv01:8006`, almacenamiento `local` (plantillas) y `local-lvm` (discos) | U6, ver ADR 0005 |
| VMs de Abdel en VMware | `.vmx` y discos en `Documents\Virtual Machines\raiz\<host>`; SCSI LSI Logic en ranura PCI 16, NICs `vmxnet3` en 160 (NAT, `ens160`) y 192 (puente, `ens192`); EFI | Creación desde código (`aprovisionamiento/vmware/`), ADR 0011 |
| Datos de arranque por guestinfo | `guestinfo.raiz.{host,github,authkey,modo,ip}` (entrada; la authkey se borra al terminar) y `guestinfo.raiz.{estado,huella}` (salida); unidad `raiz-primer-arranque.service`, registro `/var/log/raiz-primer-arranque.log` | Preparar la VM sin entrar a ella, ADR 0011 |
| Contenedor `hq-xal-srv01` | LXC vmid 100 en hq-xal-hv01, Debian 13, puente `vmbr0`: DHCP en `dev` y `lan` (el puente sale por el NAT de VMware), 10.10.1.15/16 fija solo en `final` | Issue #29; nombre con la función `srv` de la ficha 6.2. Desde #75 ya no usa la IP fija en `lan`: ahí no tenía salida a internet |
| DNS interno | unbound en `hq-xal-srv01`, zona `int.litoralcafe.mx` (A y PTR de cada host del inventario), SOA/NS `hq-xal-srv01.int.litoralcafe.mx`, TTL 300 s; nombres de internet reenviados al resolvedor del DHCP | U6, issue #75, ADR 0012 |
| Publicación del DNS en el laboratorio | `hq-xal-hv01:53` (udp y tcp) → contenedor, tabla nftables `ip raiz_dns` en `/etc/nftables.d/raiz-dns.nft`; `net.ipv4.ip_forward=1` en `/etc/sysctl.d/90-raiz-dns.conf` | El contenedor está detrás del NAT de VMware (ADR 0012) |
| Sondeo del DNS | blackbox `dns_dns_interno`: `hq-xal-mon01.int.litoralcafe.mx` A → 10.10.1.11; alerta `DnsCaido` | U1/U6, `mon_servicios_dns` |
