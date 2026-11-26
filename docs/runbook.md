# Runbook

## Reconstruir desde cero (demostración para el auditor)
1. Crear las VMs base (Debian 13 / Windows Server 2025) con los nombres del inventario.
2. Ejecutar `scripts/preparar-vm-debian.sh` o `scripts/preparar-vm-windows.ps1` en cada una.
3. `make nube-aplicar`
4. `make aplicar ENTORNO=final`
5. Verificaciones: ver `pruebas/`.

## Destruir
- Nube: `make nube-destruir`
- VMs locales: apagar y eliminar desde el hipervisor; quitar los equipos en la consola de Tailscale.

## Incidentes frecuentes
<!-- Se llena durante el semestre -->
