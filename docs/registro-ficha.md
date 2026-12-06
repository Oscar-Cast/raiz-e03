# Registro de datos nuevos (regla "Registrar lo nuevo" de la ficha)

Todo nombre, IP o dato técnico que no estaba en la Ficha Maestra v2.0 se anota en el
mismo PR que lo introduce.

**Dónde anotarlo:** en el archivo de tu unidad dentro de [`registro-ficha/`](registro-ficha/), no
en este índice. Así cada PR toca solo su archivo y los merges no chocan. La tabla de IPs fijas
de abajo la mantiene el orquestador junto con `inventario/`: si tu PR necesita una IP nueva,
pídela en el issue o en un contrato.

| Archivo | Unidad | Dueño |
|---|---|---|
| [`general.md`](registro-ficha/general.md) | General (laboratorio, red y cuentas técnicas) | orquestador |
| [`u1-monitoreo.md`](registro-ficha/u1-monitoreo.md) | U1 · Monitoreo | Abdel |
| [`u2-carga.md`](registro-ficha/u2-carga.md) | U2 · Estrés y rendimiento | Abdel |
| [`u3-correo.md`](registro-ficha/u3-correo.md) | U3 · Correo (Linux y Windows) | Fátima |
| [`u4-nas.md`](registro-ficha/u4-nas.md) | U4 · NAS y respaldos | Abdel |
| [`u5-identidad.md`](registro-ficha/u5-identidad.md) | U5 · Identidad (LDAP, Active Directory, IdP) | Fátima |
| [`u6-virtualizacion.md`](registro-ficha/u6-virtualizacion.md) | U6 · Virtualización | Abdel |
| [`u7-nube-portal.md`](registro-ficha/u7-nube-portal.md) | U7 · Nube y portal | orquestador |
| [`u8-reconstruccion.md`](registro-ficha/u8-reconstruccion.md) | U8 · Reconstrucción | orquestador |

## IPs fijas asignadas (rango .10–.49 de servidores)

| Host | IP | Sitio | Unidad | Responsable |
|---|---|---|---|---|
| hq-xal-ctl01 | 10.10.1.10 | HQ-XAL | U2/U8 | orquestador |
| hq-xal-mon01 | 10.10.1.11 | HQ-XAL | U1 | Abdel |
| hq-xal-ldap01 | 10.10.1.12 | HQ-XAL | U5 | Fátima |
| hq-xal-idp01 | 10.10.1.13 | HQ-XAL | U5 | Fátima |
| hq-xal-hv01 | 10.10.1.14 | HQ-XAL | U6 | Abdel |
| hq-xal-srv01 | 10.10.1.15 (reservada; en `dev` usa DHCP) | HQ-XAL | U6 | Abdel |
| ben-coa-srv01 | 10.10.17.10 | BEN-COA | heredado | Abdel |
| ben-coa-mail01 | 10.10.17.11 | BEN-COA | U3 | Fátima |
| ben-coa-nas01 | 10.10.17.12 | BEN-COA | U4 | Abdel |
| ben-cor-dc01 | 10.10.49.10 | BEN-COR | U5 | Fátima |
| ben-cor-mail01 | 10.10.49.11 | BEN-COR | U3 | Fátima |
| nube-app01 | 10.20.1.10 | NUBE | U7 | orquestador |
| nube-db01 | 10.20.2.10 | NUBE | U7 | orquestador |
