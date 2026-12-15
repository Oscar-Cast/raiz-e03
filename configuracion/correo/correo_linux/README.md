# Rol `correo_linux` — correo de litoralcafe.mx en Linux (U3)

Servidor de correo en **ben-coa-mail01** (Debian 13): Postfix + Dovecot 2.4 + OpenDKIM + OpenDMARC.
Los buzones y las listas salen del LDAP (#23), así que no hay cuentas locales que mantener.
Es el **MX único** de litoralcafe.mx; el correo de las personas de `ou=cordoba` se reenvía con STARTTLS a
ben-cor-mail01 (reparto por sitio, ADR 0003/0007; contrato en `docs/contratos/correo.md`).

| Pieza | Qué hace |
|---|---|
| Postfix 3.10 | Recibe en el 25 (entrante) y en el **587 con STARTTLS obligatorio + AUTH** (envío). Sin relay abierto |
| Dovecot 2.4 | IMAP en el **143 con STARTTLS obligatorio**; autentica contra el LDAP por bind del usuario; entrega por LMTP en Maildir (`/var/vmail/<dominio>/<usuario>`) |
| OpenDKIM | Firma lo enviado con `s=raiz2026` (la misma llave del vault que usa el correo Windows) y verifica lo que llega |
| OpenDMARC | Evalúa SPF y DMARC de lo que llega y agrega `Authentication-Results` |
| LDAP | Cuenta `cn=correo,ou=servicios` (solo lectura, contraseña `vault_ldap_bind_correo_password`); StartTLS validando el certificado del LDAP |

## Buzones, listas y alias
- **Buzón**: toda persona del LDAP con `mail=<uid>@litoralcafe.mx`, **menos `ou=cordoba`** (su correo va a
  ben-cor-mail01, transporte `cordoba` con `smtp_tls_security_level=encrypt`). Entra con su dirección completa.
  Bajas (`pwdAccountLockedTime=000001010000Z`) no tienen buzón, no envían ni entran; temporales vencidas no
  pueden entrar (el LDAP rechaza su bind; ver `docs/contratos/ldap.md`).
- **monitoreo@**: cuenta de servicio `cn=monitoreo,ou=servicios` (contraseña `vault_correo_monitoreo_password`),
  solo para enviar alertas por el 587.
- **Listas**: cada grupo de `ou=grupos` es una lista `<grupo>@litoralcafe.mx` que se expande a los `mail` de sus miembros.
  `ti@litoralcafe.mx` = grupo `ti`. Para cambiar quién la recibe se cambia el grupo en el rol `ldap`, no aquí.
- **Alias fijos** (`correo_linux_alias`): `postmaster@`, `dmarc@`, `abuse@` → rsolis.
- Solo se puede enviar con la dirección propia (`reject_sender_login_mismatch` en el 587) y nadie usa una
  dirección nuestra sin autenticarse: el 25 no tiene SASL, así que ahí se rechaza todo remitente
  `@litoralcafe.mx` (`check_sender_access`), salvo ben-cor-mail01 (`/etc/postfix/servidores-correo.cidr`),
  que entrega lo que envía Córdoba. En `dev` su IP de Tailscale se resuelve al aplicar: si esa VM se
  recrea, vuelve a aplicar el rol. Borra antes su equipo viejo en la consola de Tailscale: si sigue ahí, el
  nombre resuelve a la IP vieja, la corrida pasa y el correo de Córdoba se rechaza.
- Hacia ben-cor-mail01 Postfix se presenta como `ben-coa-mail01.litoralcafe.mx`: hMailServer también se
  anuncia como `mail.litoralcafe.mx` y, con el mismo nombre, Postfix lo tomaría como un bucle.

## Variables principales
| Variable | Por defecto | Para qué |
|---|---|---|
| `correo_linux_ldap_host` | `hq-xal-ldap01` | En `dev` se usa su nombre corto (Tailscale); en `lan`/`final`, su IP de la ficha |
| `correo_linux_alias` | postmaster/dmarc/abuse → rsolis | Alias fijos |
| `correo_linux_sitio_windows`, `correo_linux_windows_host` | `cordoba`, `ben-cor-mail01` | Reparto por sitio |
| `correo_linux_spf`, `correo_linux_dmarc` | ver `defaults/main.yml` | Lo que se publica en DNS |
| `correo_linux_dns_lab` | `entorno != 'final'` | **Solo laboratorio**: unbound local con MX/A/SPF/DKIM/DMARC (ver abajo) |
| `correo_linux_dns_interno` | `dns_interno` del inventario (vacío en `dev`) | DNS de la ficha para `int.` y `ad.litoralcafe.mx` (#104) |
| `correo_linux_receptor_lab` | `entorno != 'final'` | **Solo laboratorio**: receptor de prueba en el 2525 |

### Solo laboratorio (ADR 0007)
`litoralcafe.mx` no existe en internet, así que con `correo_linux_dns_lab: true` la VM usa un **unbound local**
(`nameserver 127.0.0.1`, `search <tailnet>`) que publica los registros del correo, reenvía la zona de
Tailscale a 100.100.100.100 y **todo lo demás al DNS que entrega el DHCP de la NAT** (la VM conserva DNS y apt si tailscaled se cae).
En `lan` también reenvía `int.litoralcafe.mx` y `ad.litoralcafe.mx` al DNS interno (`dns_interno`, ADR 0012);
si ese DNS está apagado solo fallan esas dos zonas. En `final` no hay unbound local: la VM usa el DNS interno
con la tarea `dns` del rol `comun`.
Se fija `tailscale set --accept-dns=false` y `nohook resolv.conf` en dhcpcd para que nadie reescriba `resolv.conf`.

Con `correo_linux_receptor_lab: true` hay un segundo smtpd en `10.10.17.11:2525` que hace de "cliente europeo":
lo enviado a `*@prueba.lab.litoralcafe.mx` sale por SMTP hacia él, pasa por OpenDKIM/OpenDMARC como cualquier
correo entrante y queda en el buzón local `/var/mail/receptor-lab`. En `entorno=final` ambas se apagan solas.

No se agrega firewall: la política de nftables de la VM es `accept`. Si alguien agrega uno, debe permitir 22 y 9100
además de 25, 587 y 143.

## Probar
```
make probar LIMITE=ben-coa-mail01 ENTORNO=dev      # dos veces: la segunda con changed=0
```
Aceptación (correo enviado por el 587 al receptor de prueba, encabezados en `/var/mail/receptor-lab`):
```
Authentication-Results: mail.litoralcafe.mx; dkim=pass (2048-bit key) header.d=litoralcafe.mx header.s=raiz2026
Authentication-Results: mail.litoralcafe.mx; spf=pass smtp.mailfrom=litoralcafe.mx
Authentication-Results: mail.litoralcafe.mx; dmarc=pass (p=quarantine dis=none) header.from=litoralcafe.mx
```
Otras comprobaciones hechas: AUTH sin TLS en el 587 no se ofrece; IMAP sin TLS responde `LOGINDISABLED` /
`PRIVACYREQUIRED`; relay hacia fuera sin autenticar → `554 Relay access denied`; remitente ajeno →
`553 not owned by user`; contraseña incorrecta → rechazada; `ti@` llega al buzón de rsolis.

## Certificado
Autofirmado de laboratorio en `/etc/ssl/correo/mail.crt` (SAN: `mail.litoralcafe.mx`, nombre del host, 10.10.17.11).
En final se reemplaza por uno emitido para `mail.litoralcafe.mx`.
