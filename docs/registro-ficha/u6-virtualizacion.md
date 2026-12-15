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
| Reenvío de `ad.litoralcafe.mx` | unbound de `hq-xal-srv01` reenvía la zona a `ben-cor-dc01` (10.10.49.10, sale de `groups['ad']`) como `forward-zone` + `domain-insecure`, solo en `lan` y `final` (`hv_dns_reenvios_entornos`); se verifica con SOA y `_ldap._tcp.dc._msdcs.ad.litoralcafe.mx` SRV | Contrato #104 (#95): las VMs que usan el DNS interno encuentran el dominio de AD; ADR 0012 |
| Ruta del contenedor a la red de la ficha (`lan`) | Servicio `raiz-ruta-ficha` dentro de `hq-xal-srv01`: `10.10.0.0/16 via <IP de hv01 en vmbr0>`; en hv01, tabla `ip raiz_dns`: `iifname "vmbr0" oifname "<tarjeta con la IP de la ficha>" ip daddr 10.10.0.0/16 masquerade`. Solo si `hv_dns_ruta_ficha` (lan); en dev se quitan el servicio, su copia en `/etc/raiz/ct100/` y la regla | En `lan` el contenedor sale por el NAT de VMware, que no ve 10.10.0.0/16; sin ruta no llega a dc01 (revisión del #114) |
| Sondeo del DNS | blackbox `dns_dns_interno`: `hq-xal-mon01.int.litoralcafe.mx` A → 10.10.1.11; alerta `DnsCaido` | U1/U6, `mon_servicios_dns` |
