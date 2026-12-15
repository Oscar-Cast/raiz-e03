# ADR 0017 — Capa de configuración: Ansible con un solo inventario y roles por dueño

- Estado: aceptado
- Fecha: 2026-12-11
- Autor: orquestador (zs24013043)

## Contexto
Doce hosts (diez Debian, dos Windows Server 2025) en cuatro sitios, configurados por tres personas.
Todo debe poder reconstruirse con el código y aplicarse dos veces sin cambios (idempotencia),
y un componente destruido en el simulacro se recupera solo con el código y el runbook.

## Decisión
- **Ansible**, sin agente, desde hq-xal-ctl01. Linux por SSH; **Windows por OpenSSH** de Windows
  Server 2025 con PowerShell (sin WinRM).
- **Un solo inventario** (`inventario/hosts.yml`) con `ip_ficha`, `anfitrion`, `dueno` y `unidad`.
  `entorno` decide cómo se llega: `dev` por los nombres de Tailscale; `lan` y `final` por la IP de la ficha.
- **Un rol por servicio**, en la carpeta de su dueño (`configuracion/<area>/<rol>`), y un solo
  `configuracion/site.yml` con el orden de dependencias: base común → LDAP → AD → IdP → NAS →
  hipervisor → correo → base → portal → agentes → monitoreo.
- **Secretos en Ansible Vault** (`group_vars/all/vault.yml`); `.vault_pass` solo en ctl01.
- **Contratos entre servicios** por issue (`docs/contratos/`) en lugar de editar roles ajenos.
- **Verificación como código**: `pruebas/verificar.yml` (solo lectura) después de aplicar;
  `make crear` corre aplicar, idempotencia y verificar.

## Alternativas consideradas
- **Salt / Puppet**: necesitan agente o maestro en cada VM, otra pieza que también hay que reconstruir.
- **PowerShell DSC para Windows**: nativo, pero serían dos herramientas y dos lenguajes;
  `ansible.windows` y `microsoft.ad` cubren AD y hMailServer.
- **Scripts de shell**: no son idempotentes por sí solos y no tienen inventario.

## Consecuencias
- **Costo**: US$ 0.
- La segunda corrida con `changed=0` es la prueba de idempotencia, y `make crear` la hace sola.
- Quién más lo entiende: cualquiera que lea YAML; cada rol tiene README con variables y prueba.
- Riesgo: un solo nodo de control. Se mitiga con el repositorio en GitHub y `.vault_pass` como
  única entrada manual para recrear ctl01.
