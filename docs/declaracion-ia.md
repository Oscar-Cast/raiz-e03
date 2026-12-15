# Declaración de uso de fuentes e inteligencia artificial

## Herramientas de IA usadas

Cada integrante trabajó con **Claude Code** (Anthropic) en su propia computadora, con las reglas
de `CLAUDE.md` (dueños por carpeta, una rama por issue, secretos solo en el vault, idempotencia) y
un rol personal en `CLAUDE.local.md`. El orquestador usó además el subagente `revisor-ficha`
(`.claude/agents/`) para revisar cada PR contra la Ficha Maestra.

## Qué se generó con IA

| Área | Con IA | Hecho o decidido por el equipo |
|---|---|---|
| Roles de Ansible, scripts, Terraform, Makefile | Primer borrador del código y de los README | Decisiones de diseño (ADR), qué servicio y dónde, nombres e IPs según la ficha |
| ADR | Redacción y comparación de alternativas | Elección final y firma de cada ADR |
| Revisión de PRs | Primera revisión con `revisor-ficha` (nombres, IPs, DNS, LDAP, secretos, idempotencia) | Aprobación en GitHub por una persona distinta del autor |
| Documentación (runbook, defensa, as-built) | Redacción a partir del código y de los resultados medidos | Mediciones, tiempos y capturas reales |

## Cómo se verificó lo generado

1. **Nada entró a `main` sin PR** y sin revisión de otra persona del equipo.
2. **Cada rol se aplicó dos veces** sobre las VMs reales; la segunda con `changed=0` (`make crear`
   lo comprueba solo en la fase de idempotencia).
3. **Verificación funcional** con `make verificar-servicios` después de cada cambio integrado.
4. **Pruebas de falla reales**: VMs destruidas y recreadas, contenedores borrados, disco del RAID
   fallado, nube destruida y recreada (runbook, #31, #87). Los tiempos son medidos, no estimados,
   salvo donde se indica.
5. **Secretos**: `make secretos` (gitleaks sobre todo el historial) con 0 hallazgos; las salidas de
   IA nunca recibieron `.vault_pass` (regla de `CLAUDE.md`).
6. Errores de la IA detectados en la revisión y corregidos (ejemplos en los PRs): verificación que
   esperaba 301 cuando Caddy devuelve 308 (#73), identidad administrada por el sistema que Terraform
   no conocía al planear (#74), escaneo de secretos que no detectaba llaves de Tailscale (#78).

## Fuentes

- Ficha Maestra del Caso v2.0 (`docs/FichaMaestra.pdf`) y enunciado del Proyecto Integrador
  (`docs/ProyectoIntegradorFinal.pdf`).
- Documentación oficial: Debian 13, Ansible y sus colecciones, Terraform `azurerm`, Microsoft
  Learn (Azure, Windows Server, AD DS), Keycloak, Prometheus, Grafana, Postfix, Dovecot,
  hMailServer, Proxmox VE, Caddy, Tailscale. Cada ADR cita las suyas.

## Firmas

| Integrante | Rol | Declaración propia (qué usó con IA y cómo lo verificó) |
|---|---|---|
| Oscar (Oscar-Cast, zs24013043) | Orquestador | Aprovisionamiento, nube, portal, base común y orquestación generados con Claude Code; verificados como arriba |
| Fátima (honeyclownby) | Operadora (identidad y correo) | Con Claude Code generé el código, la documentación y los PRs de identidad y correo: los roles `active_directory`, `ldap`, `idp`, `correo_windows` y `correo_linux`, y los scripts que crean las VMs Windows (#96). También lo usé para diagnosticar fallas, aplicar los roles y correr las pruebas. Yo di las instrucciones, elegí entre las opciones propuestas, autoricé los cambios y su publicación, y coordiné con Oscar y Abdel; también hice a mano en las VMs lo que no se podía de forma remota. Se verificó aplicando cada rol dos veces (la segunda con `changed=0`), con `make verificar-servicios`, con la cuenta `uprueba` entrando a dos servicios y con la revisión de Oscar o Abdel en cada PR. Ejemplo de error de la IA corregido: reconectó Tailscale en ben-cor-mail01 sin `--unattended`, y la VM no volvía a la red al reiniciar. |
| Abdel (TheEbu10) | Operador (almacenamiento, monitoreo, virtualización, pruebas) | *Completar* |
