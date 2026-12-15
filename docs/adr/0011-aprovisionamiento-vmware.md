# ADR 0011 — VMs de VMware creadas desde código: ISOs desatendidas, vmrun y guestinfo

- Estado: propuesto
- Fecha: 2026-12-09
- Autor: Abdel
- Dueño de `aprovisionamiento/vmware/`: Abdel. `aprovisionamiento/` sigue siendo del orquestador
  (regla 1 de `CLAUDE.md`); la carpeta propia por hipervisor se aceptó en la revisión del #81 y en #80.

## Contexto
El enunciado (U6) pide que las VMs se creen desde código y sin intervención manual, y la
reconstrucción desde cero (U8, #31) debe poder medirse. hq-xal-hv01 (Proxmox VE), ben-coa-srv01,
ben-coa-mail01 y ben-coa-nas01 corren en VMware Workstation en la laptop de Abdel: se crearon a mano
con la interfaz y se prepararon entrando a cada una para ejecutar `preparar-vm-debian.sh` con la
llave de Tailscale. `crear-vm-debian.ps1` (VirtualBox) no sirve aquí: VirtualBox y VMware no
comparten formato de VM ni herramienta de instalación desatendida.

## Decisión
- **`.vmx` escrito por un script** (`aprovisionamiento/vmware/crear-vm.ps1`) a partir de
  `maquinas.psd1`, con discos creados por `vmware-vdiskmanager` y la VM controlada con `vmrun`
  (ambos vienen con Workstation). Las ranuras PCI se fijan en el `.vmx` (SCSI en 16, NICs en 160
  y 192) para que los nombres que ya usa Ansible no cambien: `pci-0000:00:10.0` en el NAS,
  `ens160`/`ens192` en todos.
- **ISOs desatendidas construidas desde el repo** (`construir-isos.sh`, con `xorriso` y
  `proxmox-auto-install-assistant`): preseed para Debian 13 y `answer.toml` para Proxmox VE. La
  contraseña de root solo entra como hash al construir; no está en el repo.
- **Datos de cada VM por guestinfo de VMware** (`vmrun writeVariable … guestVar`): nombre, modo,
  IP de la ficha (leída de `inventario/hosts.yml`), usuarios de GitHub (`maquinas.psd1`) y llave de
  Tailscale. Una unidad systemd en la VM los lee con `vmware-rpctool`, ejecuta el mismo
  `scripts/preparar-vm-debian.sh` que el resto del equipo con `MODO` e `IP_FICHA`, y responde su
  estado y la huella SSH por el mismo canal. Así una sola ISO sirve para las tres VMs Debian, y la
  llave de Tailscale no queda escrita en ningún archivo: la VM la borra de guestinfo al leerla y
  `crear-vm.ps1` la sobrescribe al terminar, aunque falle.
- **La unidad corre una sola vez**: al terminar (bien o mal) se desactiva, y si quedó lista se
  borra. guestinfo lo puede escribir cualquier proceso de la VM; si la unidad siguiera activa,
  alguien podría poner sus llaves en `ansible` en el siguiente arranque. Además valida el nombre,
  la IP y cada usuario de GitHub.
- **Tiempos por fase** (crear, instalar, preparar) en `tiempos.csv`, para el RTO del runbook.
- Las VMs nuevas van a una carpeta propia (`Virtual Machines\raiz`) con una marca
  (`creada-por-crear-vm.txt`): `crear-vm.ps1` nunca toca una VM existente y `destruir-vm.ps1` solo
  borra carpetas con esa marca. Las viejas pueden quedar apagadas como respaldo.
- Las ISOs llevan el hash de la contraseña de root: no se comparten ni se suben a ningún lado.

## Alternativas consideradas
- **Packer (plugin vmware)**: el estándar para esto, pero agrega una herramienta más en Windows,
  su plugin necesita VNC y SSH hacia la VM durante la instalación (la red NAT de VMware lo complica)
  y produce una plantilla que luego hay que clonar; para cuatro VMs distintas no ahorra pasos.
- **Vagrant con el proveedor de VMware**: requiere la utilidad de pago `vagrant-vmware-utility` y
  cajas base de terceros.
- **Clonar una VM plantilla (`vmrun clone`)**: rápido, pero la plantilla sería otra cosa hecha a
  mano y las VMs clonadas comparten la identidad de la plantilla (machine-id, llaves SSH) si no se
  limpian.
- **Una ISO por VM con su nombre adentro**: evita guestinfo, pero son tres copias de 3.8 GB y la
  llave de Tailscale quedaría dentro de un archivo.

## Consecuencias
- **¿Cuánto cuesta?** Nada en licencias. Construir las ISOs tarda unos 7 min (una vez); crear una
  VM lleva el tiempo de la instalación de Debian o Proxmox más la preparación (ver `tiempos.csv`).
- **¿Quién más lo entiende?** Son dos scripts cortos (PowerShell y bash) y archivos de respuesta
  estándar de Debian y Proxmox; el README de `aprovisionamiento/vmware/` explica el flujo y cómo
  probarlo sin tocar el inventario (`-Prueba`).
- **¿Qué le digo al auditor?** Desde un `.vmx` inexistente hasta una VM en la tailnet con el
  usuario `ansible` sin tocar la VM; después sigue `make aplicar`. Lo único manual que queda es
  generar la llave de Tailscale (reutilizable, caducidad corta), que es a propósito. Probado de
  verdad con ben-coa-srv01 el 2026-12-09: 316 s hasta entrar a la tailnet.
- Depende de VMware Workstation en Windows; si las VMs se mueven a otro hipervisor, este código no
  aplica (las rutas del NAS ya están documentadas para VirtualBox en el runbook).
