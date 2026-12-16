# raiz-e03 — Proyecto RAÍZ como Código

Infraestructura de Grupo Litoral Café S.A. de C.V. reconstruible desde cero
(Administración Avanzada de Servicios · UV · FEI · LICIC).

> Reemplaza `eNN` por su número de equipo en: este README, `Makefile` (variable `EQUIPO`)
> e `inventario/group_vars/all/main.yml`.

## Equipo

| Rol | Persona | Matrícula | Servicios |
|---|---|---|---|
| Orquestador | <nombre> | <matrícula> | Nube (U7), automatización (U8), integración |
| Operador | Fátima | <matrícula> | Directorio e identidad (U5), correo (U3) |
| Operador | Abdel | <matrícula> | Virtualización (U6), almacenamiento (U4), monitoreo (U1), carga (U2) |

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
- `docs/ARRANQUE.md` — cómo poner a funcionar el equipo paso a paso (empieza aquí)
- `docs/registro-ficha.md` — datos nuevos que no estaban en la ficha (índice; un archivo por unidad en `docs/registro-ficha/`)
- `docs/adr/` — decisiones de arquitectura
- `CLAUDE.md` — reglas que siguen los agentes de Claude Code
