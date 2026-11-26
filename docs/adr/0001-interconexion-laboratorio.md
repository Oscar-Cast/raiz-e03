# ADR 0001 — Interconexión del laboratorio distribuido con Tailscale

- Estado: aceptado
- Fecha: <AAAA-MM-DD>
- Autor: orquestador

## Contexto
El equipo tiene tres integrantes y cada uno hospeda VMs en su propia laptop. El nodo de control
(hq-xal-ctl01) debe alcanzar todas las VMs para aplicar la configuración con Ansible, y los
servicios deben verse entre sí (p. ej. correo → LDAP, monitoreo → todos).

## Decisión
Cada VM se une a una tailnet común con su nombre de host de la ficha y la etiqueta `tag:raiz`.
Una política ACL permite tráfico solo hacia y entre VMs etiquetadas; las laptops anfitrionas no
son accesibles entre integrantes. En el entorno `final` (reconstrucción para el auditor) se
usan las IPs de la ficha sobre una sola máquina o la nube.

## Alternativas consideradas
- WireGuard manual: más control, pero más configuración y llaves que rotar a mano.
- Una sola laptop con todas las VMs: simple, pero no cabe en RAM (dos Windows Server).
- Todo en la nube: consume créditos educativos rápidamente.

## Consecuencias
- (+) Cero configuración de red en casa/escuela; funciona detrás de NAT.
- (−) En `dev` las IPs reales de la ficha no se usan para el transporte; se compensa con el
  entorno `final`.
- (−) Si una laptop está apagada, sus VMs no están disponibles.
