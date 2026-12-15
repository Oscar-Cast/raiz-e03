# VMs de BEN-COA y el hipervisor en VMware Workstation (laptop de Abdel). Las lee crear-vm.ps1
# (interfaz comun en #80). La IP de la ficha NO va aqui: se lee de inventario/hosts.yml (ip_ficha).
#   Extras : discos adicionales en GB, en scsi0:1, scsi0:2, ... El NAS los busca por
#            /dev/disk/by-path/pci-0000:00:10.0-scsi-0:0:N:0 (inventario/host_vars/ben-coa-nas01.yml).
#   GitHub : llaves que se ponen en el usuario "ansible" (decision del equipo, runbook paso 2)
# Para pruebas: crear-vm.ps1 -Nombre ben-hua-nas99 -Prueba -Perfil ben-coa-nas01
@{
  'hq-xal-hv01'    = @{ Tipo = 'proxmox'; Cpus = 2; MemoriaMB = 4096; DiscoGB = 32; Extras = @();           GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'ben-coa-srv01'  = @{ Tipo = 'debian';  Cpus = 1; MemoriaMB = 1024; DiscoGB = 16; Extras = @();           GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'ben-coa-mail01' = @{ Tipo = 'debian';  Cpus = 1; MemoriaMB = 2048; DiscoGB = 20; Extras = @();           GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'ben-coa-nas01'  = @{ Tipo = 'debian';  Cpus = 1; MemoriaMB = 1024; DiscoGB = 16; Extras = @(2, 2, 2, 2); GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
}
