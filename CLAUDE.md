# CLAUDE.md — Proyecto RAÍZ (Grupo Litoral Café)

Este repositorio es el Proyecto Integrador "RAÍZ como Código" de Administración Avanzada de
Servicios (UV · FEI · LICIC). La fuente única de verdad es la **Ficha Maestra del Caso v2.0**
(`docs/FichaMaestra.pdf`). Si algo de este archivo la contradice, gana la ficha.
El enunciado del proyecto está en `docs/ProyectoIntegradorFinal.pdf`: alcance obligatorio
(sección 3), condiciones de aprobación, entregables (7), defensa con simulacro de 15 min (8) y rúbrica
(9). La ficha gana sobre el enunciado salvo que este declare una excepción explícita (ficha 1.1).

## Quién eres en esta sesión

Somos tres personas, cada una con su propio Claude Code en su propia computadora. **Antes de
hacer cualquier cosa, lee `CLAUDE.local.md`** (archivo personal, no versionado) para saber tu rol.
Si no existe, pregunta: "¿Eres el orquestador, operador-fatima u operador-abdel?" y sugiere copiar
la plantilla correspondiente de `docs/plantillas/`.

| Rol | Persona | Dueño de (escribe y mantiene) | Hospeda VMs |
|---|---|---|---|
| orquestador | (tú, líder) | `aprovisionamiento/`, `configuracion/portal/`, `configuracion/comun/`, `contenedores/`, `Makefile`, `inventario/`, `README.md` | hq-xal-ctl01, hq-xal-mon01, hq-xal-ldap01, hq-xal-idp01 |
| operador-fatima | Fátima | `configuracion/directorio/`, `configuracion/correo/` | ben-cor-dc01, ben-cor-mail01 |
| operador-abdel | Abdel | `configuracion/almacenamiento/`, `configuracion/monitoreo/`, `configuracion/virtualizacion/`, `pruebas/` | ben-coa-srv01, ben-coa-mail01, ben-coa-nas01, hq-xal-hv01 |

"Dueño" = quién escribe el rol. "Hospeda" = en qué laptop corre la VM (se decide por RAM; se
puede cambiar en `inventario/hosts.yml`, variable `anfitrion`).

## Reglas de trabajo (todos los roles)

1. **No edites carpetas de otro dueño.** Si necesitas algo de otro servicio, abre un issue con la
   plantilla "Contrato entre servicios" en lugar de cambiar su código.
2. **Una rama por issue**: `<rol>/<numero-issue>-<descripcion-corta>`, p. ej.
   `fatima/12-rol-ldap`. Nunca hagas push directo a `main`. Nunca uses `git push --force`.
3. **Todo cambio entra por pull request** usando la plantilla. Lo revisa otra persona del equipo.
4. **Secretos**: nunca en el repositorio, en issues, en PRs ni en mensajes de commit. Van en
   `inventario/group_vars/all/vault.yml` cifrado con Ansible Vault. En documentación escribe
   `<SECRETO>`. Nunca leas ni muestres `.vault_pass`.
5. **Idempotencia**: todo rol debe poder ejecutarse dos veces seguidas sin cambios en la segunda
   ejecución (`changed=0`). Verifícalo antes de abrir el PR.
6. **Registrar lo nuevo**: si introduces un nombre, IP o dato que no está en la ficha, agrégalo a
   `docs/registro-ficha/<tu-unidad>.md` en el mismo PR (índice y reglas en `docs/registro-ficha.md`).
7. Antes de ejecutar comandos destructivos (borrar VMs, discos, `terraform destroy`, reformatear),
   explícale al humano qué vas a hacer y espera su confirmación.

## Convenciones obligatorias (ficha, sección 6)

- **SO base**: Debian 13 "trixie" (servicios Linux) · Windows Server 2025 (servicios Windows).
- **Hosts**: `<clave-sitio>-<funcion><nn>` en minúsculas, sin acentos ni guiones bajos
  (`ben-coa-mail01`). FQDN interno: `<host>.int.litoralcafe.mx`.
  Funciones: srv, hv, mon, mail, nas, ldap, dc, idp, app, db, ctl.
- **Sitios y bloques**: HQ-XAL 10.10.0.0/20 · BEN-COA 10.10.16.0/20 · BEN-HUA 10.10.32.0/20 ·
  BEN-COR 10.10.48.0/20 · NUBE 10.20.0.0/16 · Laboratorio IaC 10.10.240.0/20.
- **Subredes /24 por sitio**: servidores, usuarios, gestión (ver `inventario/group_vars/all/red.yml`).
  Dentro de cada /24: .1 puerta de enlace · .2–.9 red · .10–.49 servidores fijos · .50–.99
  reservado · .100–.250 DHCP.
- **DNS**: zona interna `int.litoralcafe.mx` (NUNCA `.local`). Públicos: `mail.`, `tienda.`,
  `trazabilidad.`, `sso.litoralcafe.mx`. Laboratorio: `lab.litoralcafe.mx`. Selector DKIM: `raiz2026`.
- **Directorio LDAP**: base `dc=litoralcafe,dc=mx`; OUs `personas/{xalapa,coatepec,huatusco,cordoba,
  itinerantes,temporales}`, `grupos` (cn=ti, cn=calidad-exportacion, cn=planta-<sitio>), `servicios`.
  uid = inicial + primer apellido, minúsculas, sin acentos. Temporales: prefijo `tmp-` y expiran
  fin de febrero.
- **Active Directory**: dominio `ad.litoralcafe.mx`, NetBIOS `LITORAL`, en `ben-cor-dc01`.
- **IdP**: realm `litoralcafe`; un cliente OIDC por app (portal-trazabilidad, tienda, monitoreo,
  webmail); MFA obligatorio para cuentas administrativas.
- **Nube**: recursos `raiz-<equipo>-<sitio>-<recurso>`; etiquetas obligatorias `proyecto=raiz`,
  `equipo=eNN`, `sitio=<clave>`, `responsable=<matricula>`, `expira=AAAA-MM-DD`.

## Cómo se conecta todo

- Las VMs viven en las tres laptops. **Modo por omisión `lan`**: las tres laptops están en la
  misma red; cada VM tiene un adaptador NAT (internet) y un adaptador Puente con su IP de la
  ficha y máscara /16, así que todo 10.10.0.0/16 se ve directamente. **Modo `dev`** (cada quien
  en su casa): las VMs se ven por Tailscale con su nombre de host y la etiqueta `tag:raiz`.
- **Solo el orquestador aplica cambios a todo el inventario**, desde `hq-xal-ctl01`
  (`make aplicar`). Los operadores prueban sus roles solo contra sus propias VMs con
  `make probar LIMITE=<host>`.
- Windows se administra con Ansible por **SSH** (OpenSSH de Windows Server 2025, shell PowerShell).
- En `lan` y `final` Ansible usa las IPs de la ficha; en `dev` (`make ... ENTORNO=dev`) usa
  los nombres de Tailscale.
- **Las VMs se crean desde código y sin intervención manual** (requisito de U6/U8). Si vas a crear,
  recrear o automatizar VMs, lee primero `docs/vms-sin-interaccion.md`: dice qué significa "listo",
  el patrón probado en modo prueba en VMware (`aprovisionamiento/vmware/`) y qué le falta a cada laptop.

## Comandos útiles

```
make ayuda              # lista de objetivos
make deps               # instala colecciones de Ansible
make ping               # verifica que el orquestador alcanza todas las VMs
make lint               # ansible-lint + syntax-check
make probar LIMITE=ben-coa-nas01   # aplica site.yml solo a un host
make aplicar            # (solo orquestador) aplica todo
```
