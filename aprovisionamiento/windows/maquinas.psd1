# VMs Windows Server 2025 de la laptop de Fátima (VirtualBox). Las lee crear-vm.ps1 (contrato común en #80).
# La IP de la ficha NO va aquí: se lee de inventario/hosts.yml (ip_ficha), que es la fuente única.
#   PuertoSsh  : redirección NAT 127.0.0.1:<PuertoSsh> -> 22 (acceso desde la laptop)
#   Escritorio : $true = "experiencia de escritorio"; $false = Server Core
#   GitHub     : llaves que se ponen en el usuario "ansible" (decisión del equipo, ver runbook paso 2)
#   Puente     : (opcional) tarjeta física del adaptador puente, como la nombra VBoxManage list bridgedifs.
#                Sin ella, crear-vm.ps1 usa la que lleva la ruta por omisión (p. ej. el Wi-Fi).
# Para pruebas: crear-vm.ps1 -Nombre ben-hua-dc99 -Prueba -Perfil ben-cor-dc01 (puerto 2298).
# ben-cor-dc01 debe quedar lista antes que ben-cor-mail01 (se une a su dominio al aplicar los roles).
@{
  'ben-cor-dc01'   = @{ PuertoSsh = 2241; Cpus = 4; MemoriaMB = 2048; DiscoGB = 32; Escritorio = $false; GitHub = @('Oscar-Cast', 'honeyclownby') }
  'ben-cor-mail01' = @{ PuertoSsh = 2242; Cpus = 4; MemoriaMB = 3072; DiscoGB = 40; Escritorio = $true;  GitHub = @('Oscar-Cast', 'honeyclownby') }
}
