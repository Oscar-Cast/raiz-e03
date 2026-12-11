# Pruebas de carga y verificaciones (U2) — dueño: Abdel

Agrega `-e entorno=dev --vault-password-file .vault_pass` cuando trabajes por Tailscale.

| Prueba | Qué demuestra | Cómo |
|---|---|---|
| `nas-restauracion.yml` | U4: un archivo respaldado se restaura idéntico (SHA-256) | `ansible-playbook pruebas/nas-restauracion.yml` |
| `nas-falla-disco.yml` | U4: con un disco fallido el arreglo sigue en línea, se reconstruye solo y el disco se reincorpora | `ansible-playbook pruebas/nas-falla-disco.yml` |
| `nas-montaje.yml` | U4: un cliente Linux (ben-coa-srv01) monta el NAS por SMB 3.1.1 cifrado como `nas-prueba`, escribe y lee; el archivo queda en el RAID con el grupo de la planta; otro recurso se niega | `ansible-playbook pruebas/nas-montaje.yml` |
| `nas-montaje-windows.ps1` | U4: lo mismo desde un cliente Windows (laptop o VM), sin dejar conexiones abiertas | `.\pruebas\nas-montaje-windows.ps1 [-Servidor <ip>]` (clave en `$env:NAS_CLAVE`) |
| `hv-contenedor.yml` | U6: el contenedor de prueba que crea el rol `proxmox` corre Debian 13, arrancó sin fallas y sale a internet por HTTP | `ansible-playbook pruebas/hv-contenedor.yml` |
| `verificaciones/dns.yml` | U6: el DNS interno del contenedor hq-xal-srv01 resuelve cada host del inventario a su IP de la ficha (A y PTR), da NXDOMAIN a lo inexistente, resuelve internet, y Prometheus lo sondea bien desde mon01 | `ansible-playbook pruebas/verificaciones/dns.yml` |
| `monitoreo-alerta.yml` | U1: los 12 hosts del inventario aparecen solos; al apagar la VM `victima` llega `HostCaido` y se resuelve al encenderla | `ansible-playbook pruebas/monitoreo-alerta.yml -e victima=ben-coa-srv01` |
| `carga-portal.yml` | U2: cuántos usuarios simultáneos aguanta el portal (HTTP) | `ansible-playbook pruebas/carga-portal.yml` |
| `carga-nas.yml` | U2: cuántos usuarios leyendo y guardando archivos aguanta el NAS (fio sobre el RAID) | `ansible-playbook pruebas/carga-nas.yml` |
| `carga-ad.yml` | U2: cuántas consultas LDAP simultáneas aguanta Active Directory | `ansible-playbook pruebas/carga-ad.yml` |
| `verificar.yml` | U8: verificación funcional de cada servicio después de una reconstrucción (también corre cada una sola: `verificaciones/<servicio>.yml`) | `ansible-playbook pruebas/verificar.yml` |
| `hv-repos-desde-cero.yml` | U6/U8: en un Proxmox recién instalado `apt update` falla con 401 y `proxmox_repos` lo corrige antes de `comun` | `ansible-playbook pruebas/hv-repos-desde-cero.yml` |

## Verificar solo una parte (`--limit`)

Para el video por sedes o el simulacro (#90, `make crear LIMITE=...` del #89):
`ansible-playbook pruebas/verificar.yml --limit 'hq_xal:ben_coa:nube:localhost'` (con `localhost`:
ahí corren AD, IdP, correo, portal y el resumen). Lo que queda fuera del límite no se prueba y no
cuenta como falla:

- los plays de hosts fuera del límite los salta Ansible;
- AD, IdP, correo y portal corren en `localhost` y anotan como **omitida** la sonda de un host de fuera;
- el monitoreo solo exige que estén arriba los hosts del límite; los caídos de fuera se anotan como omitidos.

El resumen termina con `OK: pasó todo lo que está dentro del límite (límite: …; hosts sin verificar:
…; omitidas: …)`. Sin `--limit` todo funciona igual que antes.

## Pruebas de carga (U2)

`carga/carga.py` es el generador (solo biblioteca estándar de Python: corre en ctl01 sin instalar
nada). Cada `carga-<servicio>.yml` corre primero la verificación funcional del servicio, sube la
carga por escalones de usuarios y guarda el resultado en `docs/pruebas-carga/`. Método, umbrales y
resultados: [docs/pruebas-carga/README.md](../docs/pruebas-carga/README.md) y
[ADR 0009](../docs/adr/0009-pruebas-de-carga.md).
