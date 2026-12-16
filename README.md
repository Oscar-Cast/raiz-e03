# raiz-e03 — Proyecto RAÍZ como Código

Infraestructura de Grupo Litoral Café S.A. de C.V. reconstruible desde cero
(Administración Avanzada de Servicios · UV · FEI · LICIC).



## Equipo

| Rol | Persona | Matrícula | Servicios |
|---|---|---|---|
| Orquestador | Oscar | s24013043 | Nube (U7), automatización (U8), integración |
| Operador | Fátima | s24013050 | Directorio e identidad (U5), correo (U3) |
| Operador | Abdel | s24013055 | Virtualización (U6), almacenamiento (U4), monitoreo (U1), carga (U2) |

## Cómo instalar el proyecto

### 1. Descargar

```powershell
git clone https://github.com/Oscar-Cast/raiz-e03.git
cd raiz-e03
```

Para revisar el proyecto sin montar nada: [`docs/entregables.md`](docs/entregables.md) enlaza los
entregables (ADR, diagrama, as-built, runbook con RTO, costos, videos de la construcción desde vacío).

### 2. Qué se necesita

- **Tres laptops con Windows** (las 10 VMs locales suman ~19 GB de RAM; las otras 2 están en Azure):
  VirtualBox 7, VMware Workstation (solo para hq-xal-hv01 y Coatepec), OpenSSH Server y Tailscale. Detalle por laptop en
  la tabla de requisitos de [Crear todo desde vacío](#crear-todo-desde-vacío-un-comando).
- **ISOs**: Debian 13 `debian-13*-amd64-DVD-1.iso` en Descargas y la de evaluación de Windows Server 2025.
- **Cuentas propias**: GitHub (con su llave SSH), una tailnet de Tailscale y una suscripción de Azure.

### 3. Adaptarlo a otro entorno

El repositorio tiene los datos del equipo e03. Para instalarlo con cuentas y laptops propias, haz un
*fork* y cambia:

| Archivo | Qué cambiar |
|---|---|
| `aprovisionamiento/laptops.psd1` | Usuario y equipo SSH (`Ssh`) y ruta del repositorio (`Repo`) de cada laptop |
| `inventario/hosts.yml` | `anfitrion` de cada VM, si se reparten distinto |
| `aprovisionamiento/{virtualbox,vmware,windows}/maquinas.psd1` | Usuarios de GitHub cuyas llaves entran a cada VM (`GitHub`) |
| `aprovisionamiento/ctl01/preparar-ctl01.sh` | `REPO`: la URL de tu *fork* (de ahí clona el nodo de control) |
| `inventario/group_vars/all/main.yml` | `responsable` (matrícula de la etiqueta de nube) |
| `docs/tailscale-acl.hujson` | Pégalo en la consola de Tailscale con los correos propios |
| `inventario/group_vars/all/vault.yml` | Está cifrado con la contraseña del equipo: bórralo y crea uno propio con `make vault-crear` (parte de `vault.yml.example`) y tu propia contraseña de vault |

Las imágenes base de Windows y las ISOs desatendidas de VMware se crean una vez con
`aprovisionamiento/windows/crear-base.ps1 -Tipo core|gui` y `aprovisionamiento/vmware/construir-isos.sh`.

### 4. Crear todo

Con lo anterior listo, un solo comando en la laptop del orquestador (sección siguiente). Para
destruirlo, [Destruir todo](#destruir-todo-un-comando). `docs/ARRANQUE.md` es la guía interna con la
que el equipo armó el repositorio; no hace falta para instalarlo.

## Crear todo desde vacío (un comando)

En la laptop del orquestador (Windows, PowerShell), en la raíz del repositorio:

```powershell
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\crear-todo.ps1
```

Crea las 12 VMs y las deja configuradas y verificadas. Primero hq-xal-ctl01 y las otras tres de esta
laptop; en paralelo, por SSH, las de Abdel (hv01 y Coatepec, VMware) y las de Fátima (Córdoba, Windows).
Luego `az login` en ctl01, y al final `make crear` en ctl01: nube con Terraform, tailnet, esperar a
las 12, aplicar, aplicar otra vez con `changed=0` y `verificar-servicios`. Se detiene en la primera
falla y dice cómo retomar (`-Desde <fase>`). Tiempos por fase en `%USERPROFILE%\raiz-crear\<fecha>\tiempos.csv`.

**Requisitos (no son VMs y no se destruyen):**

| Dónde | Qué |
|---|---|
| Las tres laptops | Repositorio en `main`; Tailscale; OpenSSH Server (Abdel y Fátima) con la llave del orquestador; sesión de Windows iniciada (Abdel y Fátima; bloqueada sirve) |
| Orquestador | VirtualBox 7, ISO `debian-13*-amd64-DVD-1.iso` en Descargas, llave del nodo de control en `%USERPROFILE%\.ssh\raiz-ctl01_ed25519` (la respalda `destruir-todo.ps1`) |
| Abdel | VMware Workstation y las ISOs desatendidas (`aprovisionamiento/vmware/construir-isos.sh`) |
| Fátima | VirtualBox 7 y las imágenes base `raiz-base-ws2025-core` y `-gui` (`aprovisionamiento/windows/crear-base.ps1`) |
| Nube | Suscripción de Azure for Students (cuenta del equipo) |

**Variables y secretos (se preguntan al empezar si no están en el entorno; nunca en el repositorio):**

| Variable | Qué es |
|---|---|
| `RAIZ_VM_CONTRASENA` | contraseña del usuario de las VMs Debian del orquestador |
| `TS_AUTHKEY` | authkey de Tailscale reutilizable con `tag:raiz` (= `vault_tailscale_authkey`) |
| `RAIZ_WIN_ANSIBLE_PASSWORD` | usuario `ansible` de las Windows (= `vault_win_ansible_password`) |
| `RAIZ_VAULT_PASS` | contraseña de Ansible Vault (queda como `.vault_pass` en ctl01) |
| `az login` | inicio de sesión en Azure con permiso de Graph (enlace y código; el único paso interactivo). `crear-todo` y `destruir-todo` lo piden solos si falta el token de ARM o el de Graph |

Qué VM va en qué laptop y con qué usuario SSH: `aprovisionamiento/laptops.psd1` e `inventario/hosts.yml`
(`anfitrion`). Tiempos esperados: ver `docs/runbook.md`, sección "Crear y destruir todo".

## Destruir todo (un comando)

```powershell
powershell -ExecutionPolicy Bypass -File .\aprovisionamiento\destruir-todo.ps1
```

Pide escribir `DESTRUIR e03` y una `TS_API_KEY` (para quitar los nodos de la tailnet). Respalda la llave
de ctl01 y su `~/raiz-crear`, destruye la nube con Terraform (`make destruir`, comprueba que el grupo de
recursos ya no existe), guarda la evidencia en `%USERPROFILE%\raiz-evidencia\<fecha>\`, quita las VMs de la
tailnet y borra las VMs de las tres laptops (ctl01 al final). No toca ISOs, imágenes base ni repositorios.

## Día a día (desde hq-xal-ctl01)

```bash
make deps
make ping ENTORNO=dev
make aplicar ENTORNO=dev     # entorno de desarrollo (VMs repartidas, vía Tailscale)
make verificar-servicios ENTORNO=dev
make nube-encender / make nube-apagar
```

## Documentación

- **`docs/entregables.md` — entregables finales (índice)** · `docs/defensa.md` — guía de la defensa y del simulacro
- `docs/arquitectura.md` (diagrama) · `docs/as-built.md` · `docs/runbook.md` (con RTO) · `docs/costos.md` · `docs/declaracion-ia.md`
- `docs/ARRANQUE.md` — guía interna con la que el equipo armó el repositorio y sus laptops
- `docs/registro-ficha.md` — datos nuevos que no estaban en la ficha (índice; un archivo por unidad en `docs/registro-ficha/`)
- `docs/adr/` — decisiones de arquitectura
- `CLAUDE.md` — reglas que siguen los agentes de Claude Code
