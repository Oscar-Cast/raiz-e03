# Las tres laptops que hospedan VMs (#72). Las leen crear-todo.ps1 y destruir-todo.ps1, que corren
# en la laptop del orquestador. Qué VM va en qué laptop: variable `anfitrion` de inventario/hosts.yml
# (aquí solo el orden en que se crean, porque hay dependencias).
#   Ssh      : usuario@equipo por Tailscale (OpenSSH de Windows; el orquestador entra con su llave).
#   Repo     : ruta del repositorio en esa laptop (debe estar en main antes de crear o destruir).
#   Crear    : carpeta de aprovisionamiento/ con su lanzar-remoto.ps1 (crea la VM en el escritorio).
#   Destruir : carpeta de aprovisionamiento/ con su destruir-vm.ps1.
#   Secretos : variables que su lanzar-remoto.ps1 lee por la entrada estándar.
#   UnaALaVez: crea una VM a la vez con las demás apagadas (la RAM no alcanza para crear una mientras
#              corre otra) y al final enciende otra vez las anteriores, con ventana y en el escritorio
#              (por SSH, sin escritorio, Windows invitado se congela). Para make crear hacen falta las dos.
@{
  orquestador = @{
    Vms = @('hq-xal-ctl01', 'hq-xal-mon01', 'hq-xal-ldap01', 'hq-xal-idp01')   # ctl01 primero: es el nodo de control
  }
  abdel = @{
    Ssh = 'abdel@loki'; Repo = 'C:\Users\abdel\raiz-e03'; Crear = 'vmware'; Destruir = 'vmware'
    Secretos = @('TS_AUTHKEY')
    Vms = @('hq-xal-hv01', 'ben-coa-nas01', 'ben-coa-srv01', 'ben-coa-mail01')
  }
  fatima = @{
    Ssh = 'fatim@honeyclown'; Repo = 'C:\raiz-e03'; Crear = 'windows'; Destruir = 'virtualbox'
    Secretos = @('RAIZ_WIN_ANSIBLE_PASSWORD', 'TS_AUTHKEY'); UnaALaVez = $true
    Vms = @('ben-cor-dc01', 'ben-cor-mail01')   # dc01 antes: mail01 se une a su dominio al aplicar
  }
}
