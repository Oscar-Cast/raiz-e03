# VMs desde código y sin interacción (U6 · U8)

Guía para que **cada quien automatice las VMs que hospeda en su laptop**. Está escrita para que
la lea una persona o su Claude Code: dice qué hay que lograr, cómo se resolvió ya en VMware
(`aprovisionamiento/vmware/`, Abdel) y qué le falta a cada laptop. **No sustituye la decisión
de cada dueño**: cada quien elige cómo hacerlo en su hipervisor, siempre que cumpla la
sección 2.

## 1. Qué pide el enunciado

- "Las VM se crean desde código… **sin intervención manual**" (U6).
- "Único punto de entrada que construye desde un entorno vacío" y otro para destruir (condición
  de aprobación; los `make crear`/`make destruir` son del orquestador y llamarán a lo de cada
  laptop).
- La reconstrucción desde cero (#31, etapa 4) se mide: los tiempos de cada fase son el RTO del
  runbook.

Hoy (2026-12-10). La llamada es la misma en las tres laptops (interfaz común, #80):
`aprovisionamiento/<carpeta>/crear-vm.ps1 -Nombre <host> [-Modo dev|lan] [-Prueba -Perfil <host>]`,
secretos solo en variables de entorno, código de salida 0 = VM preparada y una línea por VM en
`tiempos.csv` (`fecha,nombre,perfil,crear_s,instalar_s,preparar_s,total_s,estado`).

| Laptop | VMs | Crear la VM | Instalar el SO | Preparar (nombre, `ansible`, llaves, Tailscale) |
|---|---|---|---|---|
| Abdel · VMware | hv01, srv01, mail01, nas01 | ✅ `crear-vm.ps1` | ✅ ISO desatendida | ✅ automática (guestinfo) |
| Orquestador · VirtualBox | mon01, ldap01, idp01 (ctl01 aparte, #72) | ✅ `crear-vm.ps1` (#82) | ✅ `VBoxManage unattended` | ✅ automática (SSH por el NAT + entrada estándar) |
| Fátima · VirtualBox | ben-cor-dc01, ben-cor-mail01 | ❌ a mano | ❌ a mano (Windows Server 2025) | ❌ `preparar-vm-windows.ps1` pide la contraseña con `Read-Host`; Tailscale a mano |

## 2. Qué significa "listo" (igual para todas las laptops)

1. **Un comando por VM** en la laptop anfitriona lleva de "no existe la VM" a una VM con:
   - su **IP de la ficha** (`ip_ficha` de `inventario/hosts.yml`) en el adaptador puente, en
     todos los modos: los roles la usan también en `dev` (Postfix de mail01 escucha en ella,
     el rol `ldap` verifica en `ldap://<ip_ficha>`);
   - en `dev`, además, dentro de la tailnet con `tag:raiz` y respondiendo a `make ping ENTORNO=dev`
     desde ctl01; en `lan`, sin Tailscale, respondiendo en la IP de la ficha.
   Sin teclado ni ratón dentro de la VM, ni clics en el hipervisor.
2. **Entradas permitidas**: solo parámetros o variables de entorno con secretos que no pueden
   estar en el repo (llave de Tailscale **reutilizable con `tag:raiz` y caducidad corta**, porque
   `make crear` crea 9 VMs y serían 9 llaves de un solo uso; contraseña del usuario
   `ansible` de Windows = `vault_win_ansible_password`). Escribirlos en el `.vbox`/`.vmx`, en una
   ISO o en un log no vale; si el mecanismo lo obliga, se borran al terminar y se documenta.
3. **Misma red que hoy**: adaptador 1 NAT, adaptador 2 Puente (`docs/runbook.md`, paso 1). Mismo
   nombre de host que `inventario/hosts.yml` y las llaves que dice el runbook (paso 2, "Llaves en
   el usuario `ansible`").
4. **No toca VMs existentes**: si ya existe una VM con ese nombre, se detiene.
5. **Mide** cuánto tarda cada fase (crear, instalar, preparar) y lo guarda (CSV o similar).
6. **Modo prueba**: se puede correr con un nombre fuera del inventario (p. ej. `ben-hua-dc99`) sin
   gastar una llave de Tailscale, y borrar la VM después. Así se prueba sin romper nada del equipo.
7. Documentado en `docs/runbook.md` (pasos 1–2), con ADR si hubo decisión de diseño, y datos
   nuevos en `docs/registro-ficha/<unidad>.md`.

Queda manual **a propósito**: generar las llaves de Tailscale, borrar el equipo viejo en la consola
de Tailscale antes de recrear (si no, la VM entra como `<host>-1`), y la contraseña del vault.

## 3. Patrón de referencia: cómo se hizo en VMware

Archivos en `aprovisionamiento/vmware/` (detalle en su README y en el ADR 0011):

```
crear-vm.ps1 -Nombre <host> [-Modo dev|lan]     ($env:TS_AUTHKEY con la llave, solo en dev)
  1. crear     .vmx + discos (vmware-vdiskmanager), NAT + puente
  2. instalar  arranca con ISO desatendida (preseed / answer.toml); el instalador APAGA la VM;
               el script espera a que se apague y desconecta la ISO
  3. preparar  enciende y le pasa datos al huésped por un canal del hipervisor (no por archivo):
                 raiz.modo, raiz.ip (de hosts.yml), raiz.github (de maquinas.psd1),
                 raiz.authkey (solo dev) y al final raiz.host
               dentro, una unidad systemd de primer arranque los lee, borra la llave del canal y
               corre scripts/preparar-vm-debian.sh con MODO e IP_FICHA; comprueba la IP y Tailscale
               y responde en raiz.estado:
                 esperando | preparando | listo ficha=<ip>(<nic>) [ts=<ip>] | prueba … | error …
               y la huella SSH en raiz.huella; luego se desactiva (no vuelve a correr)
               el script espera "listo" o "error" y borra la llave del canal aunque falle (finally)
  4. tiempos   tiempos.csv
```

La pieza clave es el **canal del hipervisor** entre la laptop y la VM. En VMware es *guestinfo*
(`vmrun writeVariable <vmx> guestVar raiz.host …` y dentro `vmware-rpctool "info-get
guestinfo.raiz.host"`). VirtualBox tiene el equivalente: **guest properties**.

| | VMware (hecho) | VirtualBox (equivalente) |
|---|---|---|
| Escribir desde la laptop | `vmrun writeVariable <vmx> guestVar raiz.authkey <v>` | `VBoxManage guestproperty set <vm> /raiz/authkey <v> --flags=TRANSIENT,RDONLYGUEST` |
| Leer dentro (Linux) | `vmware-rpctool "info-get guestinfo.raiz.authkey"` | `VBoxControl --nologo guestproperty get /raiz/authkey` (imprime `Value: <v>`) |
| Leer dentro (Windows) | — | `& "$env:ProgramFiles\Oracle\VirtualBox Guest Additions\VBoxControl.exe" --nologo guestproperty get /raiz/authkey` |
| Responder desde la VM | `vmware-rpctool "info-set guestinfo.raiz.estado listo …"` | `VBoxControl guestproperty set /raiz/estado "listo …"` |
| Esperar en la laptop | sondeo con `vmrun readVariable` | `VBoxManage guestproperty wait <vm> /raiz/estado --timeout=<ms>` o sondeo con `get` |
| Requisito en la VM | `open-vm-tools` (Debian main) | **Guest Additions** (`VBoxManage unattended install --install-additions`) |

`TRANSIENT` hace que VirtualBox no guarde la propiedad al apagar (la llave no queda en el
`.vbox`); `RDONLYGUEST` impide que la VM la cambie. Comprueben la sintaxis exacta con
`VBoxManage guestproperty --help` en su versión: esta tabla no se probó en VirtualBox.

Alternativa más simple en VirtualBox: `VBoxManage unattended install --post-install-command`.
Corre al final de la instalación, sin Guest Additions, pero la llave queda escrita en los archivos
auxiliares de la instalación desatendida dentro de la carpeta de la VM. Si se usa, borrarlos al
terminar y anotarlo en el ADR: la llave es reutilizable mientras no caduque.

El canal puede ser distinto en cada hipervisor: el orquestador (#82) prepara por **SSH** usando el
puerto NAT de VirtualBox y manda los secretos por la **entrada estándar** de ssh. Lo que importa es
cumplir la sección 2, no usar guest properties.

## 4. Qué le falta a cada laptop

### Orquestador (VirtualBox, Debian 13): mon01, ldap01, idp01

Resuelto en #82 (`aprovisionamiento/virtualbox/crear-vm.ps1`): crea la VM, espera el SSH por el
puerto NAT y corre `preparar-vm-debian.sh` con la contraseña y la llave por la entrada estándar.

- **ctl01** es especial (#72): después de `preparar-vm-debian.sh` necesita Ansible, el repo y el
  `.vault_pass`. Lo que no sea secreto se puede automatizar igual; el `.vault_pass` es entrada
  manual permitida (sección 2.2).

### Fátima (VirtualBox, Windows Server 2025): ben-cor-dc01, ben-cor-mail01

Es lo que más falta. Su script va en `aprovisionamiento/windows/crear-vm.ps1`, con la misma
interfaz (#80) y la misma aceptación que la de VMware: carpeta propia dentro de la del orquestador.
Tres piezas:

1. **Crear la VM con código**, como `crear-vm-debian.ps1`: `VBoxManage createvm/modifyvm` con
   adaptador 1 NAT y adaptador 2 Puente, disco y RAM actuales.
2. **Instalar Windows sin interacción**. Dos caminos:
   - `VBoxManage unattended install` también instala Windows. Primero
     `VBoxManage unattended detect --iso=<iso>` para ver los índices de imagen, y elegir
     *Windows Server 2025 Standard (Desktop Experience)* con `--image-index`. Usar
     `--install-additions` si se va a usar guest properties.
   - O un `autounattend.xml` propio en el repo, metido en una ISO chica como segunda unidad de
     CD (Windows Setup lo busca en todas las unidades). Da más control (idioma, particiones,
     `FirstLogonCommands`).
   - Cuidado con el "Press any key to boot from CD or DVD" de las ISOs de Windows: con firmware
     EFI, si nadie presiona una tecla, la VM no arranca del DVD. Hay que comprobarlo en la
     primera prueba.
3. **`scripts/preparar-vm-windows.ps1` sin preguntas**:
   - La contraseña de `ansible` hoy se pide con `Read-Host`. Debe llegar como parámetro o por
     el canal del hipervisor (es `vault_win_ansible_password`).
   - Tailscale hoy se instala a mano. Debe instalarse en silencio (MSI oficial,
     `msiexec /i <msi> /quiet`) y unirse con
     `tailscale up --unattended --authkey=<llave> --hostname=<host> --advertise-tags=tag:raiz`.
     `--unattended` es necesario en Windows para que siga conectado sin sesión iniciada.
   - El nombre conviene ponerlo en `autounattend.xml` (`<ComputerName>`): así no hace falta
     `Rename-Computer` ni su reinicio. Si se usa `Rename-Computer`, el script debe continuar solo
     después (tarea programada o `RunOnce`) y responder `listo` al final.
   - La IP de la ficha en `Puente-ficha` (`-IpFicha`), en todos los modos.
   - Lo que ya sabemos de estas VMs (#31): Tailscale no arranca a tiempo con poca RAM (los roles
     ya fijan `ServicesPipeTimeout`), ignoran el apagado ACPI, y ben-cor-dc01 debe estar listo
     antes que ben-cor-mail01.

### Abdel (VMware)

Hecho. Modo prueba: NAS 4:41, Proxmox 5:15. Corrida real (2026-12-09): ben-coa-srv01 recreada en
316 s, entró a la tailnet con su nombre y la huella coincidió con la de ctl01; `make probar` dos
veces con `changed=0` en la segunda (RTO ≈ 6 min 46 s con `verificar-servicios`). Esa corrida aún
no ponía la IP de la ficha; se corrigió (`raiz.ip` → `IP_FICHA`) y falta repetirla.

## 5. Cómo probar sin romper nada

- Nombre fuera del inventario (`ben-hua-<función>99`) y modo prueba: la VM se instala y responde
  `prueba …` sin Tailscale ni llaves. Así se prueban la instalación y el canal.
- Después, borrar la VM de prueba (`destruir-vm.ps1` en VMware; `VBoxManage unregistervm --delete`
  en VirtualBox, con confirmación del humano).
- La prueba real (con llave y nombre del inventario) es en la etapa 4, con la VM vieja apagada y
  su equipo borrado en la consola de Tailscale. Después, desde ctl01: `ssh-keygen -R <host>`,
  comparar la huella, `make probar LIMITE=<host>` dos veces (`changed=0` en la segunda).
