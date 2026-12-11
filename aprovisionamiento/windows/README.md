# VMs Windows Server 2025 desde código (laptop de Fátima, VirtualBox)

Crea `ben-cor-dc01` y `ben-cor-mail01` sin entrar a ellas (#70) con la misma interfaz de las tres
laptops (#80). Carpeta a cargo de Fátima.

## Cómo funciona: imagen base + clon enlazado

Instalar Windows desde la ISO tarda ~1 h y es donde más se cuelga; un simulacro de desastre dura
15 min. Por eso (propuesta de Oscar en #70) se instala **una vez** una imagen base generalizada con
sysprep, y cada VM es un **clon enlazado** de ella que arranca en minutos. La base también se crea
por script, así que la construcción desde vacío sigue sin pasos a mano (entregable 7).

| Script | Qué hace | Cuándo | Tiempo medido |
|---|---|---|---|
| `crear-base.ps1 -Tipo core\|gui` | ISO → instalación desatendida → OpenSSH y Tailscale **sin identidad** → sysprep → instantánea `base` | Una vez (o con `-Reconstruir`) | core: 1 h 02 min |
| `crear-vm.ps1 -Nombre <host>` | Clon enlazado → nombre y contraseña temporal → `scripts/preparar-vm-windows.ps1`, IP de la ficha y Tailscale → verifica sshd por su huella | Cada reconstrucción (RTO) | 11 min (ver abajo) |

`maquinas.psd1`: tamaño de cada VM, si lleva escritorio (elige la base) y qué llaves de GitHub entran.

### Por dentro

- **Base** (`raiz-base-ws2025-core` para dc01, `raiz-base-ws2025-gui` para mail01): `VBoxManage
  unattended install` con Guest Additions (`base-postinstall.cmd`), y luego, por guestcontrol,
  `base-preparar.ps1`. No tiene nombre de la ficha, IP, llaves de host SSH ni nodo de Tailscale; si
  cambia `preparar-vm-windows.ps1` no hay que rehacerla (eso corre en cada clon).
- **Primer arranque del clon**: `SetupComplete.cmd` → `raiz-clon.ps1` (quedan en la base) toman de las
  *guest properties* el nombre y una contraseña temporal aleatoria del Administrador, renombran y
  piden un reset al anfitrión.
- **Preparación**: `preparar-dentro.ps1` corre como SYSTEM en una tarea programada: contraseña real de
  `ansible`, `scripts/preparar-vm-windows.ps1`, SSH en todos los perfiles del firewall y, en `dev`,
  `tailscale up --authkey … --hostname <host> --advertise-tags=tag:raiz --unattended`.
- **Listo** = `ssh-keyscan` por la NAT (127.0.0.1:`PuertoSsh`) devuelve la misma huella que reportó la VM.

## Uso

```powershell
# Una vez por laptop (o para el video desde vacío)
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-base.ps1 -Tipo core
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-base.ps1 -Tipo gui

# Cada VM (dc01 antes que mail01: mail01 se une al dominio). Secretos SOLO por entorno:
#   RAIZ_WIN_ANSIBLE_PASSWORD = vault_win_ansible_password
#   TS_AUTHKEY                = authkey reutilizable con tag:raiz (solo -Modo dev, el predeterminado)
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-vm.ps1 -Nombre ben-cor-dc01

# Prueba sin tocar las reales (sin Tailscale ni IP de la ficha; puerto 2298)
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\windows\crear-vm.ps1 -Nombre ben-hua-dc99 -Prueba -Perfil ben-cor-dc01
```

Código de salida 0 solo si la VM quedó preparada. Cada corrida agrega una línea a
`%USERPROFILE%\VirtualBox VMs\tiempos.csv` (`fecha,nombre,perfil,crear_s,instalar_s,preparar_s,total_s,estado`).
Si la VM ya existe, no la toca. El adaptador puente se elige solo (la tarjeta física con la ruta por
omisión, p. ej. el Wi-Fi); se puede fijar con `-Puente` o con la clave `Puente` de `maquinas.psd1`. Antes de recrear una VM real, borra su nodo viejo en la consola de
Tailscale (si no, entra como `<host>-1` y el script falla a propósito).

### En qué disco quedan

Bases, clones, capturas y `tiempos.csv` van a la carpeta por omisión de VirtualBox (o a `-Carpeta`).
Para usar otro disco sin mover lo que ya existe:

```powershell
& "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe" setproperty machinefolder "D:\VirtualBox VMs"
```

Un clon enlazado puede vivir en otro disco que su base: solo guarda las diferencias.

## Lanzarlo por SSH (orquestador, #72)

Una sesión SSH a Windows no tiene escritorio y estas VMs deben arrancar con ventana. Por eso el
orquestador no llama a `crear-vm.ps1` directo, sino a `lanzar-remoto.ps1` con los mismos parámetros.
Los secretos van por la entrada estándar (`-SecretosPorEntrada`, una línea `NOMBRE=valor` por
secreto), así no aparecen en el texto del comando SSH; sin ese parámetro se toman del entorno:

```bash
printf 'RAIZ_WIN_ANSIBLE_PASSWORD=%s\nTS_AUTHKEY=%s\n' "$clave" "$llave" |
  ssh fatim@honeyclown "powershell -NoProfile -ExecutionPolicy Bypass -File C:\raiz-e03\aprovisionamiento\windows\lanzar-remoto.ps1 -Nombre ben-cor-dc01 -SecretosPorEntrada"
```

1. Cifra los secretos con DPAPI (solo este usuario en este equipo los descifra) y los guarda con los
   parámetros en `%LOCALAPPDATA%\raiz\remoto\<trabajo>`, que solo leen el usuario y SYSTEM.
2. Registra la tarea `\RAIZ\crear <trabajo>` (nombre único por lanzamiento) de tipo *Interactive*:
   corre en la sesión de escritorio ya iniciada, sin guardar la contraseña de Windows, y la dispara.
3. La tarea lee el archivo, **lo borra** (también si falla) y llama a `crear-vm.ps1`; la VM abre su
   ventana en el escritorio.
4. El avance se ve por SSH (incluido el final del registro); al terminar borra la tarea y sale con el
   código de `crear-vm.ps1`.

Al empezar limpia los restos de un lanzamiento cortado (Ctrl+C o corte de SSH): tareas `\RAIZ\crear *`
detenidas y archivos de datos de más de 10 min. Requiere la sesión de Windows de Fátima **iniciada**
(bloqueada sirve); si no lo está, la tarea no arranca y el script lo dice en menos de un minuto.

## Secretos

Solo por variables de entorno. Viajan a la VM como guest properties `TRANSIENT,RDONLYGUEST` escritas
por la API COM de VirtualBox (no aparecen en la línea de comandos, el `.vbox` ni un disco) y se borran
al terminar. Las contraseñas temporales (instalación de la base y Administrador de cada clon) son
aleatorias, viven en un archivo de `%TEMP%` mientras corre el script y se borran al final.

## Problemas de esta laptop y cómo los resuelve el script

VirtualBox 7.2 corre aquí sobre Hyper-V (NEM, porque WSL está instalado). Visto en las pruebas:

| Síntoma | Causa | Qué hace el script |
|---|---|---|
| Windows se congela al reiniciarse (pantalla negra, el disco deja de cambiar) | Reinicio de Windows en VirtualBox sobre Hyper-V | Reset desde VirtualBox: al ver `TM: Giving up catch-up` en `VBox.log` o 8 min sin escribir en disco (máx. 3). El clon no se reinicia solo: pide el reset |
| La VM se congela sin ventana | Windows 11 frena el proceso `VBoxHeadless` | Arranca con ventana (`-Ventana gui`, predeterminado): **no la cierres** |
| EFI se cuelga al arrancar | 2 vCPU | 4 vCPU |
| Windows Setup se cuelga ("AHCI Port 0 reset") | `--discard on` | Disco sin discard |
| El DVD pide "presione una tecla" | EFI | Manda Enter al arrancar |
| El clon no lee un `autounattend.xml` en CD | Tras sysprep Windows no lo busca ahí | Guest properties + `SetupComplete.cmd` |

Cada espera tiene límite. Si se agota: captura de pantalla en `%USERPROFILE%\VirtualBox VMs\<vm>-<fecha>.png`,
borra el clon (enlazado: segundos) y reintenta una vez; si vuelve a fallar, sale con código ≠ 0 y
`tiempo_agotado` en `tiempos.csv`.
