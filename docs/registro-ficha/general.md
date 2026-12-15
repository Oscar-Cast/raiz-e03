# Registro de datos nuevos · General (laboratorio, red y cuentas técnicas)

Dueño: orquestador. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Usuario de automatización | `ansible` (Linux y Windows) | Cuenta técnica para Ansible por SSH |
| Red de interconexión de laboratorio | Tailscale, etiqueta `tag:raiz` | VMs repartidas en tres laptops (ver ADR 0001) |
| VMs Windows de BEN-COR (VirtualBox 7.2 sobre Hyper-V) | ben-cor-dc01: 4 vCPU, 2 GB RAM, disco dinámico 32 GB, Server Core · ben-cor-mail01: 4 vCPU, 3 GB RAM, disco dinámico 40 GB, con escritorio · SATA con caché de E/S del host activada | La laptop anfitriona tiene 16 GB de RAM y poco disco; con 2 vCPU el firmware EFI se cuelga en esta laptop, y sin caché de E/S la instalación se traba |
| VMs Debian de HQ-XAL (VirtualBox, laptop del orquestador) | hq-xal-mon01: 1 vCPU, 1 GB, SSH NAT `127.0.0.1:2223` · hq-xal-ldap01: 1 vCPU, 1 GB, `:2224` · hq-xal-idp01: 2 vCPU, 2 GB, `:2225` · hq-xal-ctl01: `:2222` · disco dinámico 20 GB (definidas en `aprovisionamiento/virtualbox/maquinas.psd1`) | Keycloak necesita 2 GB; el puerto NAT permite entrar desde la laptop aunque falle Tailscale (#69) |
| Nombres de adaptadores en VMs Windows | `Puente-ficha` (IP de la ficha /16) y `NAT-internet` (solo internet, no se registra en DNS) | Identificar sin ambigüedad qué NIC usa cada servicio |
| LAN física de las laptops | 192.168.100.0/24; cada laptop tiene ruta `10.10.0.0/16` en enlace por su Wi-Fi y cada VM ruta `192.168.100.0/24` en enlace por `Puente-ficha` | Las laptops y sus VMs se alcanzan en modo `lan` sin IPs secundarias en el Wi-Fi |
| Secretos nuevos en el vault | `vault_win_ansible_password` (usuario local `ansible` de las VMs Windows) | ARRANQUE.md pide guardar la contraseña de `ansible` en el vault |
| Resolvedor de las VMs Linux de los sitios (#95) | `lan`: `10.10.1.14` (hq-xal-hv01 publica el puerto 53 del contenedor hq-xal-srv01) · `final`: `10.10.1.15` (hq-xal-srv01) · respaldo: el DNS de la NAT · `search int.litoralcafe.mx` · `dev`: sin cambio (MagicDNS). No aplica a la nube, al hipervisor, a `ben-coa-mail01` (su propio unbound) ni a VMs con Tailscale | ADR 0012: la zona interna la publica srv01; variable `dns_interno` en `inventario/group_vars/all/main.yml` |
