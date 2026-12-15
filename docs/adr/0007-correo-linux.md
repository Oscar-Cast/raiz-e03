# ADR 0007 — Correo Linux con Postfix + Dovecot y buzones desde el LDAP

- Estado: propuesto
- Fecha: 2026-12-05
- Autor: Fátima

## Contexto
La U3 pide correo para litoralcafe.mx con SPF, DKIM y DMARC que pasen en el servidor del cliente europeo.
El correo de Córdoba corre en hMailServer (ADR 0003); Coatepec (ben-coa-mail01, Debian 13) necesita un servidor
Linux, y litoralcafe.mx necesita un solo punto de entrada (ficha 6.4). Las personas ya viven en el LDAP (#23) con bajas y temporales controladas por ppolicy, así que mantener
otra lista de cuentas en el correo duplicaría el trabajo y abriría la puerta a buzones de gente dada de baja.

En el laboratorio `litoralcafe.mx` no existe en internet y no hay un servidor externo real donde comprobar los
encabezados.

## Decisión
- **Reparto por sitio** (decisión del orquestador, ver ADR 0003): ben-coa-mail01 es el **MX único**
  (`MX 10 mail.litoralcafe.mx`) y tiene los buzones de todas las personas del LDAP **menos `ou=cordoba`**,
  más `ti@`, `postmaster@`, `dmarc@`, `abuse@` y la cuenta de envío `monitoreo@` (`cn=monitoreo,ou=servicios`).
  El correo para Córdoba se acepta aquí y se reenvía a ben-cor-mail01 por SMTP con **STARTTLS obligatorio**
  (transporte `cordoba`, buscado en el LDAP). Solo ben-cor-mail01 entrega aquí como `@litoralcafe.mx` sin
  autenticarse; en el 25 (sin SASL, el envío es solo por el 587) se rechaza cualquier otro remitente
  `@litoralcafe.mx`, y en el 587 cada quien solo usa su dirección (`reject_sender_login_mismatch`).
- **Postfix 3.10 + Dovecot 2.4 + OpenDKIM + OpenDMARC**, todo de los paquetes de Debian 13.
- Buzones, listas y autenticación **desde el LDAP** con la cuenta de solo lectura `cn=correo,ou=servicios` y
  StartTLS validando el certificado del LDAP. Dovecot autentica **por bind del propio usuario**, así el LDAP aplica
  bajas y temporales sin lógica extra en el correo. Además, las bajas (centinela de ppolicy) se excluyen de
  buzones, remitentes e inicio de sesión, y el rol `ldap` las saca de sus grupos (listas). Cada grupo de `ou=grupos` es una lista (`ti@` = grupo `ti`).
- Envío solo por **587 con STARTTLS + AUTH**; IMAP solo con STARTTLS (143). Sin POP3.
- DKIM con la **misma llave y selector** (`raiz2026`) que el correo Windows, para que ambos servidores firmen igual.
- **Solo laboratorio, cada uno detrás de una variable** (por defecto `entorno != 'final'`):
  - `correo_linux_dns_lab`: unbound local que publica MX/A/SPF/DKIM/DMARC de litoralcafe.mx, reenvía
    la zona de Tailscale (`tailnet_sufijo`) a MagicDNS (100.100.100.100) y todo lo demás al DNS que entrega el
    DHCP de la NAT. En `lan`, `int.` y `ad.litoralcafe.mx` van al DNS interno (ADR 0012, #104). Tailscale con `--accept-dns=false`.
  - `correo_linux_receptor_lab`: smtpd en el 2525 que simula al cliente europeo: recibe por SMTP real lo enviado a
    `prueba.lab.litoralcafe.mx`, lo pasa por OpenDKIM/OpenDMARC y lo guarda en un buzón local para revisar
    `Authentication-Results`.

## Alternativas consideradas
- **Cuentas locales o archivo de contraseñas en Dovecot**: más simple, pero duplica el alta/baja de personas y no
  respeta ppolicy. Descartado.
- **iRedMail / Mailcow**: instalan todo de golpe, pero traen su propia base de usuarios, panel web y muchos
  servicios que la VM (2 GB, 1 núcleo) no aguanta y que Ansible no gestiona bien. Descartado.
- **rspamd en lugar de OpenDKIM + OpenDMARC**: más moderno, pero pide Redis y más memoria. Se puede revisar si se
  agrega antispam.
- **Probar contra Gmail u otro servidor externo**: el dominio no existe en internet y el puerto 25 de salida
  suele estar bloqueado; no da resultados repetibles.
- **Que Tailscale maneje todo el DNS de la VM**: si tailscaled se cae la VM pierde DNS (y apt). Por eso solo la
  zona de Tailscale va a MagicDNS.

## Consecuencias
- Si ben-coa-mail01 cae, el correo de internet queda en cola en los remitentes (un solo MX); Córdoba sigue
  leyendo su buzón en ben-cor-mail01.
- Dar de baja a una persona en el LDAP corta también su correo, sin pasos extra. Cambiar una lista es cambiar un grupo.
- El correo depende del LDAP: si hq-xal-ldap01 no responde, el entrante queda en cola (no se pierde) y nadie puede
  autenticarse. En `dev` la conexión va por Tailscale.
- Dovecot 2.4 no pasa `ssl_client_ca_file` a libldap: la CA del LDAP se fija en `/etc/ldap/ldap.conf`
  (`TLS_CACERT`). Es la única CA LDAP que usa la VM.
- Costo: cero en licencias; todo es software de Debian. Mantenimiento: actualizaciones normales de Debian.
- Para el auditor: SPF/DKIM/DMARC comprobados con encabezados reales (`spf=pass dkim=pass dmarc=pass`), sin relay
  abierto y sin contraseñas en claro (587 y 143 exigen TLS).
- En `final` las variables de laboratorio se apagan solas; antes de producción: registros en el DNS
  público y certificado emitido para `mail.litoralcafe.mx`.
