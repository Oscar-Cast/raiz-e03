# ADR 0005 — Hipervisor tipo 1 de HQ-XAL: Proxmox VE

- Estado: propuesto
- Fecha: 2026-11-30
- Autor: Abdel

## Contexto
U6: el servidor físico de Coatepec falla dos veces en una semana, en plena cosecha. Todo corre en
hardware dedicado, configurado a mano sitio por sitio (ficha, sección 5). La ficha pide un
hipervisor **tipo 1, a elección del equipo**, en `hq-xal-hv01` (sección 7.1), administrable con
Ansible como el resto de RAÍZ. La Ing. Solís preguntará cuánto cuesta y quién más lo entiende.

## Decisión
**Proxmox VE 9** (basado en Debian 13 "trixie", con KVM y LXC) con el repositorio
`pve-no-subscription`:
- es tipo 1 (KVM en el kernel), gratuito y de código abierto (AGPL);
- usa la misma base que el resto de los servidores Linux de la ficha (Debian 13), así que el
  equipo ya sabe operarlo y Ansible lo administra por SSH sin agentes;
- corre **contenedores LXC y VMs KVM** en la misma consola web, con respaldos (`vzdump`) y
  clúster/HA si se agregan más nodos;
- se instala sin intervención con la ISO automática (`proxmox-auto-install-assistant`) y el rol
  `proxmox` deja la configuración y los contenedores como código.

## Alternativas consideradas
- **VMware ESXi / vSphere**: el estándar de la industria, pero tras la compra de Broadcom se
  licencia por suscripción y por núcleo, y las funciones de gestión (vCenter, respaldos, HA) son
  de pago. No cabe en el presupuesto de la empresa para tres plantas.
- **Hyper-V (Windows Server 2025)**: tipo 1 y conocido por quien administra BEN-COR, pero requiere
  licencia de Windows Server por núcleo y el Hyper-V Server gratuito se descontinuó.
- **XCP-ng**: tipo 1 y libre, pero basado en Xen y CentOS; es otra plataforma que aprender y tiene
  menos documentación en español.
- **KVM directo sobre Debian (libvirt)**: lo mismo por debajo, pero sin consola web, plantillas ni
  respaldos integrados; habría que construir todo eso a mano.

## Consecuencias
- **Costo**: $0 en licencias. La suscripción del fabricante es opcional (se paga por socket de
  CPU, por año) y solo hace falta si la empresa quiere el repositorio enterprise y soporte.
- **Quién más lo entiende**: cualquier administrador Debian; la consola web en `:8006` permite que
  alguien sin Ansible vea y reinicie contenedores.
- **Qué le decimos al auditor**: los servicios ya no dependen de una máquina física; el
  hipervisor y sus contenedores se reconstruyen con `make probar LIMITE=hq-xal-hv01`, y la
  verificación está en `pruebas/hv-contenedor.yml`.
- **Limitación del laboratorio**: sin virtualización anidada (la laptop usa Hyper-V/WSL2), solo
  corren contenedores LXC; por eso el contenedor de prueba es LXC. En hardware real se suman VMs KVM.
- **Siguiente paso**: respaldar los contenedores con `vzdump` al NAS de BEN-COA (U4) y, con un
  segundo nodo, activar alta disponibilidad para que una falla física no detenga la cosecha.
