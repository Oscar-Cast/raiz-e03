# VMs Debian de la laptop del orquestador (VirtualBox). Las usa crear-vms.ps1.
# La IP de la ficha NO va aquí: se lee de inventario/hosts.yml (ip_ficha), que es la fuente única.
#   PuertoSsh : redirección NAT 127.0.0.1:<PuertoSsh> -> 22 (acceso desde la laptop)
#   GitHub    : llaves que se ponen en el usuario "ansible" (decisión del equipo, ver runbook paso 2)
# hq-xal-ctl01 no está: es el nodo de control y se reconstruye aparte (#72).
@{
  'hq-xal-mon01'  = @{ PuertoSsh = 2223; Cpus = 1; MemoriaMB = 1024; GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'hq-xal-ldap01' = @{ PuertoSsh = 2224; Cpus = 1; MemoriaMB = 1024; GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
  'hq-xal-idp01'  = @{ PuertoSsh = 2225; Cpus = 2; MemoriaMB = 2048; GitHub = @('Oscar-Cast', 'honeyclownby', 'TheEbu10') }
}
