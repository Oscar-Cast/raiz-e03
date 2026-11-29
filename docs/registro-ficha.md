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
| VMs Windows de BEN-COR (VirtualBox 7.2 sobre Hyper-V) | ben-cor-dc01: 4 vCPU, 2 GB RAM, disco dinámico 32 GB, Server Core · ben-cor-mail01: 4 vCPU, 3 GB RAM, disco dinámico 40 GB, con escritorio · SATA con caché de E/S del host activada | La laptop anfitriona tiene 16 GB de RAM y poco disco; con 2 vCPU el firmware EFI se cuelga en esta laptop, y sin caché de E/S la instalación se traba |
| Nombres de adaptadores en VMs Windows | `Puente-ficha` (IP de la ficha /16) y `NAT-internet` (solo internet, no se registra en DNS) | Identificar sin ambigüedad qué NIC usa cada servicio |
| LAN física de las laptops | 192.168.100.0/24; cada laptop tiene ruta `10.10.0.0/16` en enlace por su Wi-Fi y cada VM ruta `192.168.100.0/24` en enlace por `Puente-ficha` | Las laptops y sus VMs se alcanzan en modo `lan` sin IPs secundarias en el Wi-Fi |
