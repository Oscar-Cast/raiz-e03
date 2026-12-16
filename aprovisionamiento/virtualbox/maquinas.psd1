# VMs Debian de la laptop del orquestador (VirtualBox). Las lee crear-vm.ps1 (contrato común en #80).
# La IP de la ficha NO va aquí: se lee de inventario/hosts.yml (ip_ficha), que es la fuente única.
#   PuertoSsh : redirección NAT 127.0.0.1:<PuertoSsh> -> 22 (acceso desde la laptop)
#   GitHub    : llaves que se ponen en el usuario "ansible" (decisión del equipo, ver runbook paso 2)
# Para pruebas: crear-vm.ps1 -Nombre ben-hua-mon99 -Prueba -Perfil hq-xal-mon01 (puerto 2299).
# hq-xal-ctl01 (#72): nodo de control. crear-todo.ps1 lo crea primero y luego lo completa con
# aprovisionamiento/ctl01/preparar-ctl01.sh. Solo lleva la llave del orquestador (runbook, paso 2).
@{
  'hq-xal-ctl01'  = @{ PuertoSsh = 2222; Cpus = 2; MemoriaMB = 2048; GitHub = @('Oscar-Cast') }
  'hq-xal-mon01'  = @{ PuertoSsh = 2223; Cpus = 1; MemoriaMB = 1024; GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'hq-xal-ldap01' = @{ PuertoSsh = 2224; Cpus = 1; MemoriaMB = 1024; GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'hq-xal-idp01'  = @{ PuertoSsh = 2225; Cpus = 2; MemoriaMB = 2048; GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
}
