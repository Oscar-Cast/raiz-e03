# Prompts de inicio para cada Claude Code

Red del equipo (misma LAN, 192.168.100.0/24):

| Persona | Laptop | Rol | VMs que hospeda |
|---|---|---|---|
| Fátima | 192.168.100.5 | operador-fatima | ben-cor-dc01 (10.10.49.10), ben-cor-mail01 (10.10.49.11) |
| Abdel | 192.168.100.12 | operador-abdel | ben-coa-nas01 (10.10.17.12), ben-coa-mail01 (10.10.17.11), hq-xal-hv01 (10.10.1.14) |
| Orquestador | 192.168.100.39 | orquestador | hq-xal-ctl01 (10.10.1.10), hq-xal-mon01 (10.10.1.11), hq-xal-ldap01 (10.10.1.12), hq-xal-idp01 (10.10.1.13) |

Las IPs 192.168.100.x son de las laptops; las VMs usan las IPs 10.10.x.x de la ficha en el
adaptador Puente (máscara /16). Ambas conviven en la misma red física.

Cómo usar: cada quien descomprime el kit (o clona el repo), abre una terminal en esa carpeta,
ejecuta `claude` y pega SU prompt. Claude Code pedirá permiso antes de cada comando: léelo
antes de aprobar.

---

## Prompt 1 — Orquestador (en tu laptop Windows, 192.168.100.39)

```
Soy el ORQUESTADOR del Proyecto RAÍZ. Lee CLAUDE.md, docs/ARRANQUE.md y docs/prompts-inicio.md.
Copia docs/plantillas/CLAUDE.local.orquestador.md a CLAUDE.local.md.

Trabajamos en modo LAN: mi laptop es 192.168.100.39, Fátima 192.168.100.5, Abdel 192.168.100.12.
Mi laptop es Windows con VirtualBox. Usa VBoxManage para todo.

Fase A (hazla y detente a reportar):
1. Verifica que VBoxManage funciona y dime la RAM libre y los núcleos de mi laptop.
2. Haz ping a 192.168.100.5 y 192.168.100.12 y dime si hay aislamiento de clientes.
3. Dime qué adaptador de red de mi laptop está en 192.168.100.0/24 (será el del modo Puente).
4. Dime si ya tengo una ISO de Debian 13 netinst; si no, dime la URL oficial para descargarla
   (no la descargues sin preguntarme).

Fase B (solo cuando yo te lo confirme):
Crea con VBoxManage la VM hq-xal-ctl01 (Debian 13, 2 vCPU, 2 GB RAM, 20 GB disco, adaptador 1
NAT, adaptador 2 Puente sobre el adaptador de la red 192.168.100.0/24) usando instalación
desatendida (VBoxManage unattended install) con usuario local y contraseña que yo te daré
en el momento. Después dime cómo ejecutar scripts/preparar-vm-debian.sh en MODO=lan con
IP_FICHA=10.10.1.10. Repite para hq-xal-mon01, hq-xal-ldap01 e hq-xal-idp01 solo si te lo pido.
```

Después, ya dentro de la VM `hq-xal-ctl01` (Linux), se instala Claude Code ahí y desde esa
sesión se hace la Fase 1 de docs/ARRANQUE.md (repo en GitHub, vault, issues). Esa es la sesión
orquestadora "de verdad": la de Windows solo crea VMs.

---

## Prompt 2 — Fátima (192.168.100.5)

```
Soy FÁTIMA, OPERADORA del Proyecto RAÍZ (identidad y correo). Lee CLAUDE.md, docs/ARRANQUE.md
y docs/prompts-inicio.md. Copia docs/plantillas/CLAUDE.local.operador-fatima.md a CLAUDE.local.md.

Modo LAN: mi laptop es 192.168.100.5; el orquestador es 192.168.100.39 y Abdel 192.168.100.12.
Hospedo 2 VMs Windows Server 2025: ben-cor-dc01 (10.10.49.10) y ben-cor-mail01 (10.10.49.11).

Fase A (hazla y detente a reportar):
1. Dime mi sistema operativo, RAM libre, núcleos y si tengo VirtualBox (VBoxManage) instalado.
2. Calcula si me alcanzan ~8 GB para mis dos VMs Windows; si no, propón alternativas
   (Server Core para el DC, menos RAM, mover una VM a otra laptop).
3. Haz ping a 192.168.100.39 y 192.168.100.12.
4. Dime qué adaptador de mi laptop está en 192.168.100.0/24.
5. Dime si tengo la ISO de evaluación de Windows Server 2025; si no, dónde la descargo
   (no la descargues sin preguntarme).

Fase B (solo cuando lo confirme): crea con VBoxManage ben-cor-dc01 (2 vCPU, 4 GB RAM, 50 GB,
adaptador 1 NAT, adaptador 2 Puente) con instalación desatendida, y luego guíame para
ejecutar scripts/preparar-vm-windows.ps1 con -IpFicha 10.10.49.10. Después lo mismo para
ben-cor-mail01 con 10.10.49.11.
```

---

## Prompt 3 — Abdel (192.168.100.12)

```
Soy ABDEL, OPERADOR del Proyecto RAÍZ (plataforma y operación). Lee CLAUDE.md, docs/ARRANQUE.md
y docs/prompts-inicio.md. Copia docs/plantillas/CLAUDE.local.operador-abdel.md a CLAUDE.local.md.

Modo LAN: mi laptop es 192.168.100.12; el orquestador es 192.168.100.39 y Fátima 192.168.100.5.
Hospedo: ben-coa-nas01 (10.10.17.12), ben-coa-mail01 (10.10.17.11) y hq-xal-hv01 (10.10.1.14).

Fase A (hazla y detente a reportar):
1. Dime mi sistema operativo, RAM libre, núcleos, si tengo VirtualBox (VBoxManage) y si mi CPU
   permite virtualización anidada (para Proxmox dentro de VirtualBox).
2. Haz ping a 192.168.100.39 y 192.168.100.5.
3. Dime qué adaptador de mi laptop está en 192.168.100.0/24.
4. Dime si tengo la ISO de Debian 13 netinst y la de Proxmox VE; si no, dónde descargarlas
   (no descargues sin preguntarme).

Fase B (solo cuando lo confirme): crea con VBoxManage ben-coa-nas01 (Debian 13, 1 vCPU,
1 GB RAM, disco de 16 GB + 4 discos extra de 2 GB para RAID, adaptador 1 NAT, adaptador 2
Puente) con instalación desatendida y guíame para ejecutar scripts/preparar-vm-debian.sh con
MODO=lan IP_FICHA=10.10.17.12. Después ben-coa-mail01 (10.10.17.11). hq-xal-hv01 lo vemos
al final, según la prueba de virtualización anidada.
```

---

## Cuando las VMs estén listas

Cada quien comenta en el grupo "VMs listas". El orquestador, desde `hq-xal-ctl01`:
```
make ping
```
Si todo responde, sigue la Fase 4 de docs/ARRANQUE.md (issues → ramas → PRs).

---

## Prompts para automatizar las VMs sin interacción (U6 · U8, diciembre 2026)

La rúbrica pide que las VMs se creen desde código sin intervención manual. Las de Abdel (VMware)
ya lo hacen. Cada quien pega el suyo en Claude Code, en su laptop, dentro del repo actualizado
(`git pull origin main`).

### Orquestador (VirtualBox: ctl01, mon01, ldap01, idp01)

```
Soy el ORQUESTADOR del Proyecto RAÍZ. Lee CLAUDE.md, CLAUDE.local.md y docs/vms-sin-interaccion.md
completo, y como referencia aprovisionamiento/vmware/ (README, crear-vm.ps1 y guest/) y el ADR 0011.

Objetivo: que aprovisionamiento/virtualbox/crear-vm-debian.ps1 deje cada VM preparada sin entrar a
ella (sección 4, "Orquestador"), cumpliendo TODOS los puntos de la sección 2 de la guía.

Fase A (detente a reportar):
1. Dime mi versión de VirtualBox y comprueba con --help la sintaxis de `VBoxManage guestproperty`
   (set con --flags, get, wait) y de `VBoxManage unattended install` (--install-additions,
   --post-install-command).
2. Propón el diseño: cómo pasa la llave a la VM (guest properties o post-install-command), qué
   archivos cambias y qué agregas. No escribas código todavía.

Fase B (cuando lo apruebe): implementa en una rama nueva, pruébalo en modo prueba con un nombre fuera
del inventario (p. ej. ben-hua-srv99), mide los tiempos, borra la VM de prueba (pídeme confirmación)
y actualiza runbook, ADR y registro. No toques mis VMs reales ni gastes llaves de Tailscale.
```

### Fátima (VirtualBox: ben-cor-dc01, ben-cor-mail01, Windows Server 2025)

```
Soy FÁTIMA, OPERADORA del Proyecto RAÍZ. Lee CLAUDE.md, CLAUDE.local.md y docs/vms-sin-interaccion.md
completo, y como referencia aprovisionamiento/vmware/ (README, crear-vm.ps1 y guest/) y el ADR 0011.

Objetivo: que mis dos VMs Windows Server 2025 se creen, instalen y preparen sin interacción
(sección 4, "Fátima"), cumpliendo TODOS los puntos de la sección 2 de la guía.

Fase A (detente a reportar):
1. Dime mi versión de VirtualBox, RAM libre y dónde está mi ISO de Windows Server 2025.
2. Corre `VBoxManage unattended detect --iso=<mi ISO>` y dime qué índices de imagen tiene.
3. Revisa scripts/preparar-vm-windows.ps1 y dime qué partes son interactivas.
4. Propón el diseño: unattended de VirtualBox o autounattend.xml propio, cómo llegan la contraseña de
   ansible (vault_win_ansible_password) y la llave de Tailscale sin quedar en archivos, cómo sigue
   después del reinicio por Rename-Computer. No escribas código todavía.

Fase B (cuando lo apruebe): implementa en una rama nueva, en aprovisionamiento/windows/ (carpeta
propia acordada en #80). No edites el resto de aprovisionamiento/ ni scripts/: si preparar-vm-windows.ps1
necesita cambios, abre un issue de Contrato entre servicios o propónselo al orquestador. Prueba en modo prueba con un nombre fuera del
inventario (p. ej. ben-hua-dc99), mide los tiempos, borra la VM de prueba (pídeme confirmación) y
actualiza runbook, ADR y registro. No toques mis VMs reales ni gastes llaves de Tailscale.
```
