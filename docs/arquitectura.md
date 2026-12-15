# Arquitectura de RAÍZ (diagrama lógico y de red)

Coincide con lo desplegado: los nombres, las IPs y los grupos salen de `inventario/hosts.yml`, y la
nube de `aprovisionamiento/nube/main.tf`. En `dev` las VMs se alcanzan por Tailscale
(`tag:raiz`); en `lan` y `final`, por las IPs de la ficha.

## Red y sitios

```mermaid
flowchart LR
  subgraph HQ["HQ-XAL · 10.10.0.0/20 (laptop del orquestador + hv01 en la de Abdel)"]
    ctl01["hq-xal-ctl01 · 10.10.1.10<br/>nodo de control: Ansible, Terraform, az"]
    mon01["hq-xal-mon01 · 10.10.1.11<br/>Prometheus, Alertmanager, Blackbox, Grafana (Podman)"]
    ldap01["hq-xal-ldap01 · 10.10.1.12<br/>OpenLDAP"]
    idp01["hq-xal-idp01 · 10.10.1.13<br/>Keycloak (Podman) + nginx"]
    hv01["hq-xal-hv01 · 10.10.1.14<br/>Proxmox VE"]
    srv01["hq-xal-srv01 · LXC en hv01<br/>DNS int.litoralcafe.mx (unbound)"]
    hv01 --- srv01
  end
  subgraph COA["BEN-COA · 10.10.16.0/20 (laptop de Abdel, VMware)"]
    coasrv["ben-coa-srv01 · 10.10.17.10<br/>servidor heredado"]
    coamail["ben-coa-mail01 · 10.10.17.11<br/>Postfix + Dovecot (MX único)"]
    coanas["ben-coa-nas01 · 10.10.17.12<br/>RAID 5 + repuesto, Samba, rsnapshot"]
  end
  subgraph COR["BEN-COR · 10.10.48.0/20 (laptop de Fátima, VirtualBox)"]
    dc01["ben-cor-dc01 · 10.10.49.10<br/>AD ad.litoralcafe.mx"]
    cormail["ben-cor-mail01 · 10.10.49.11<br/>hMailServer"]
  end
  subgraph NUBE["NUBE · Azure northcentralus · 10.20.0.0/16"]
    app01["nube-app01 · 10.20.1.10<br/>portal + tienda (Docker Compose) + Caddy HTTPS"]
    db01["nube-db01 · 10.20.2.10<br/>PostgreSQL"]
    blob[("Blob raize03nuberesp<br/>respaldos de la base")]
  end
  internet(("Internet")) -- "443/80 (NSG solo a app01)" --> app01
  TS{{"Tailscale · tag:raiz<br/>(dev; en lan, red 10.10.0.0/16)"}}
  ctl01 -. "SSH Ansible" .- TS
  TS -.- HQ & COA & COR & NUBE
  app01 -- "5432 TLS" --> db01
  db01 -- "identidad administrada" --> blob
```

## Flujos

```mermaid
flowchart TB
  persona(("Persona")) -->|"1. abre"| portal["Portal / tienda / Prometheus / Grafana"]
  portal -->|"2. redirige (OIDC)"| idp["Keycloak · realm litoralcafe<br/>OTP obligatorio para ti"]
  idp -->|"3. bind StartTLS"| ldap["OpenLDAP<br/>dc=litoralcafe,dc=mx"]
  idp -->|"4. token"| portal

  subgraph Respaldos
    db["nube-db01"] -->|"pg_dump diario 01:30"| blob[("Blob (30 días)")]
    db -.->|"SMB3 cifrado (#101)"| nas["ben-coa-nas01"]
    nas -->|"rsnapshot + prueba de restauración"| nas
  end

  subgraph Monitoreo
    prom["Prometheus (mon01)"] -->|"ping/SSH/HTTP/DNS"| todos["12 hosts del inventario"]
    prom -->|"node_exporter :9100"| todos
    prom --> am["Alertmanager"] -->|"587 STARTTLS"| correo["ben-coa-mail01 → ti@"]
    graf["Grafana"] --> prom
  end

  subgraph Correo
    coa["ben-coa-mail01 (MX único)"] -->|"ou=cordoba, STARTTLS"| cor["ben-cor-mail01"]
    cor -->|"buzones autenticados"| ad["AD ben-cor-dc01"]
    coa -->|"buzones y listas"| ldap
  end
```

## Capas y dónde vive el código

| Capa | Herramienta | Carpeta | ADR |
|---|---|---|---|
| Aprovisionamiento local | PowerShell + VBoxManage / vmrun, preseed, imagen base Windows | `aprovisionamiento/virtualbox` (HQ, en main) · `aprovisionamiento/vmware` (PR #81) · Windows con imagen base (PR #96) | 0016 |
| Aprovisionamiento nube | Terraform (azurerm 4) | `aprovisionamiento/nube` | 0002, 0014, 0015 |
| Configuración | Ansible (`configuracion/site.yml`) | `configuracion/` | 0017 |
| Contenedores | Podman (Keycloak, Grafana), Docker Compose (portal, Caddy), LXC (DNS) | `contenedores/`, roles | 0018 |
| Orquestación | `make crear / destruir / verificar-servicios` | `Makefile`, `scripts/` | — |
