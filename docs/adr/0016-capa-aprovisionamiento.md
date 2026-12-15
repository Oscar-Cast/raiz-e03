# ADR 0016 — Capa de aprovisionamiento: scripts del hipervisor por laptop y Terraform para la nube

- Estado: aceptado
- Fecha: 2026-12-11
- Autor: orquestador (zs24013043), con aportes de Fátima y Abdel

## Contexto
La condición de aprobación 1 pide un **único punto de entrada que construya desde vacío**, VMs
incluidas y sin intervención manual. Las VMs viven en tres laptops con hipervisores distintos
(VirtualBox en la del orquestador y la de Fátima, VMware Workstation en la de Abdel) y la nube en
Azure. El enunciado (sección 4) acepta Terraform y los scripts del hipervisor.

## Decisión
- **Nube: Terraform** (`aprovisionamiento/nube`, `azurerm` 4 + `azapi`) desde hq-xal-ctl01, con el
  estado local en ctl01 (no se versiona). `make crear` corre `plan -out` + `apply`; `make destruir`
  deja evidencia en `~/raiz-crear/`.
- **VMs locales: un script por hipervisor con la misma interfaz** (contrato del #80):
  `crear-vm.ps1 -Nombre <host> [-Prueba -Perfil]`, los secretos solo por variables de entorno o
  stdin, código 0 = VM lista para Ansible.
  - VirtualBox Debian (HQ): ISO + preseed desatendido, `maquinas.psd1` (`aprovisionamiento/virtualbox`).
  - VMware Debian y Proxmox (Abdel): ISO con preseed/answer.toml + `vmrun` (PR #81).
  - Windows Server 2025 (Fátima): **imagen base con sysprep + clon enlazado** (PR #96); baja de
    cerca de una hora desde el ISO a minutos.
- La IP de la ficha no se duplica: los scripts la leen de `inventario/hosts.yml`.
- `preparar-vm-debian.sh` deja la VM con el usuario `ansible`, sus llaves y Tailscale, y nada más:
  todo lo demás es configuración (ADR 0017).

## Alternativas consideradas
- **Vagrant**: un solo formato, pero con proveedores distintos para VirtualBox y VMware (el de
  VMware es de pago) y boxes de Windows Server 2025 no oficiales.
- **Packer para todas las imágenes**: limpio, pero agrega otra herramienta y el tiempo de
  construcción de cada imagen. Se usa la idea (imagen base) solo donde paga: Windows.
- **Terraform con proveedores de VirtualBox/VMware**: proveedores comunitarios sin mantenimiento
  activo y sin soporte de clones enlazados en VirtualBox 7.2.

## Consecuencias
- **Costo**: US$ 0 en lo local; la nube, en `docs/costos.md`.
- Tres scripts que mantener, pero cada uno lo mantiene quien conoce su hipervisor y todos cumplen
  el mismo contrato.
- Al auditor: la nube se crea y destruye con un comando y hay evidencia; las VMs locales, con su
  script. El orquestador las encadena por SSH (`crear-todo.ps1`, #72).
- Deuda: el punto de entrada único que llama los tres scripts por SSH (#72) depende de integrar #81 y #96.
