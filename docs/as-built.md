# Ficha técnica as-built — RAÍZ e03

Lo que está desplegado, tomado del código (`inventario/hosts.yml`, `aprovisionamiento/`,
`configuracion/`). Si algo de aquí no coincide con el código, gana el código: se actualiza aquí.
Fecha de corte: 2026-12-11.

## Hosts

| Host | Sitio | IP ficha | SO | vCPU / RAM | Hipervisor (laptop) | Servicios | Rol(es) Ansible | Dueño |
|---|---|---|---|---|---|---|---|---|
| hq-xal-ctl01 | HQ-XAL | 10.10.1.10 | Debian 13 | — | VirtualBox (orquestador) | Nodo de control: Ansible, Terraform, az, gitleaks | `comun` | Oscar |
| hq-xal-mon01 | HQ-XAL | 10.10.1.11 | Debian 13 | 1 / 1 GB | VirtualBox (orquestador) | Prometheus, Alertmanager, Blackbox, Grafana 13 (Podman), Apache + mod_auth_openidc | `monitoreo` | Abdel |
| hq-xal-ldap01 | HQ-XAL | 10.10.1.12 | Debian 13 | 1 / 1 GB | VirtualBox (orquestador) | OpenLDAP (`dc=litoralcafe,dc=mx`), StartTLS | `ldap` | Fátima |
| hq-xal-idp01 | HQ-XAL | 10.10.1.13 | Debian 13 | 2 / 2 GB | VirtualBox (orquestador) | Keycloak 26.8.2 (Podman), nginx, realm `litoralcafe` | `idp` | Fátima |
| hq-xal-hv01 | HQ-XAL | 10.10.1.14 | Proxmox VE (Debian 13) | — | VMware (Abdel) | Hipervisor tipo 1; LXC `hq-xal-srv01` | `proxmox_repos`, `proxmox` | Abdel |
| hq-xal-srv01 | HQ-XAL | 10.10.1.15 (`final`) | Debian 13 (LXC) | 1 / 512 MiB | LXC en hv01 | DNS interno `int.litoralcafe.mx` (unbound) | `proxmox` (`servicio: dns`) | Abdel |
| ben-coa-srv01 | BEN-COA | 10.10.17.10 | Debian 13 | — | VMware (Abdel) | Servidor heredado | `comun` | Abdel |
| ben-coa-mail01 | BEN-COA | 10.10.17.11 | Debian 13 | — | VMware (Abdel) | Postfix 3.10, Dovecot 2.4, OpenDKIM, OpenDMARC (MX único) | `correo_linux` | Fátima |
| ben-coa-nas01 | BEN-COA | 10.10.17.12 | Debian 13 | 1 / — | VMware (Abdel) | RAID 5 + repuesto (mdadm), Samba SMB3, rsnapshot | `nas_raid` | Abdel |
| ben-cor-dc01 | BEN-COR | 10.10.49.10 | Windows Server 2025 Core | 4 / 2 GB | VirtualBox (Fátima) | AD DS `ad.litoralcafe.mx` (NetBIOS `LITORAL`), DNS de AD | `comun_windows`, `active_directory` | Fátima |
| ben-cor-mail01 | BEN-COR | 10.10.49.11 | Windows Server 2025 (escritorio) | 4 / 3 GB | VirtualBox (Fátima) | hMailServer 5.7.2 | `comun_windows`, `correo_windows` | Fátima |
| nube-app01 | NUBE | 10.20.1.10 | Debian 13 (`13-gen2`) | 2 / 1 GB (`Standard_B2ats_v2`) | Azure northcentralus | Portal y tienda (Docker Compose), Caddy 2.11.9 (HTTPS Let's Encrypt) | `portal` | Oscar |
| nube-db01 | NUBE | 10.20.2.10 | Debian 13 (`13-gen2`) | 2 / 1 GB (`Standard_B2ats_v2`) | Azure northcentralus | PostgreSQL, respaldo diario a Blob | `trazabilidad_db` | Oscar |

## Nube (Terraform, `aprovisionamiento/nube/main.tf`)

| Recurso | Nombre | Detalle |
|---|---|---|
| Grupo de recursos | `raiz-e03-nube-rg` | Etiquetas `proyecto=raiz`, `equipo=e03`, `sitio=nube`, `responsable=zs24013043`, `expira=2027-02-28` |
| Red | `raiz-e03-nube-vnet` 10.20.0.0/16 | Subredes app 10.20.1.0/24, datos 10.20.2.0/24, gestión 10.20.15.0/24 |
| NSG | reglas `https` (443) y `http` (80) | Desde Internet solo hacia 10.20.1.10; nada más entra |
| IP pública | `raiz-e03-nube-app01-pip` | Standard, estática, `raiz-e03-trazabilidad.northcentralus.cloudapp.azure.com` |
| Identidad | `raiz-e03-nube-db01-id` | Asignada por el usuario a db01; *Storage Blob Data Contributor* solo sobre el contenedor |
| Almacenamiento | `raize03nuberesp` / contenedor `trazabilidad` | LRS, TLS 1.2, sin llaves compartidas ni acceso público, borrado lógico 7 días, cool a 7 y borrado a 30 días |

## Datos de la ficha usados

- Zona interna `int.litoralcafe.mx` · AD `ad.litoralcafe.mx` / `LITORAL` · realm `litoralcafe` ·
  selector DKIM `raiz2026`.
- Clientes OIDC: `portal-trazabilidad`, `tienda`, `monitoreo`, `webmail`.
- Todo dato nuevo que no viene de la ficha está en `docs/registro-ficha/`.

## Cómo regenerarla

Los nombres, IPs, dueños y grupos salen de:
```
ansible-inventory -i inventario/hosts.yml --list
cd aprovisionamiento/nube && terraform state list && terraform output
```
