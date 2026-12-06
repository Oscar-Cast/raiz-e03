# Contrato: correo de litoralcafe.mx (Fátima)

Sin secretos: las contraseñas viven en el vault (`<SECRETO>` en los ejemplos).

## Correo Linux — ben-coa-mail01 (rol `correo_linux`, ADR 0007)
| Dato | Valor |
|---|---|
| Servidor | `mail.litoralcafe.mx` → ben-coa-mail01, 10.10.17.11 (en `dev`: `ben-coa-mail01` por Tailscale) |
| Envío (SMTP) | Puerto **587, STARTTLS obligatorio + AUTH** (PLAIN/LOGIN). Sin TLS no se ofrece AUTH |
| Entrante | Puerto 25 (solo para litoralcafe.mx; relay hacia fuera rechazado) |
| Lectura (IMAP) | Puerto **143, STARTTLS obligatorio**. Sin POP3 |
| Usuario | La dirección completa `<uid>@litoralcafe.mx` y la contraseña del LDAP |
| Remitente | Solo la dirección propia (otra → `553 not owned by user`) |
| Certificado | Autofirmado de laboratorio, `/etc/ssl/correo/mail.crt` en ben-coa-mail01 |

### Listas y alias
| Dirección | Llega a | Cómo se cambia |
|---|---|---|
| `ti@litoralcafe.mx` | Miembros del grupo LDAP `ti` (hoy rsolis) | Grupo `ti` en `ldap_grupos` del rol `ldap` |
| `<grupo>@litoralcafe.mx` | Miembros de cualquier grupo de `ou=grupos` | Igual que arriba |
| `postmaster@`, `dmarc@`, `abuse@` | rsolis | `correo_linux_alias` del rol `correo_linux` |

Para alertas (p. ej. Alertmanager) se envía **a** `ti@litoralcafe.mx`. Si un servicio necesita **enviar**, se le
da una persona/cuenta en el LDAP con su `mail` y su contraseña en el vault (abrir issue "Contrato entre servicios").

```yaml
# Ejemplo de cliente que envía por ben-coa-mail01
smtp_smarthost: mail.litoralcafe.mx:587
smtp_require_tls: true
smtp_auth_username: <cuenta>@litoralcafe.mx
smtp_auth_password: <SECRETO>
smtp_from: <cuenta>@litoralcafe.mx
```

## Registros DNS publicados
| Registro | Valor |
|---|---|
| MX | `litoralcafe.mx. MX 10 mail.litoralcafe.mx.` |
| A | `mail.litoralcafe.mx. A 10.10.17.11` |
| SPF | `v=spf1 mx ip4:10.10.49.11 -all` (incluye al correo Windows de Córdoba) |
| DKIM | `raiz2026._domainkey.litoralcafe.mx TXT "v=DKIM1; k=rsa; p=..."` (misma llave para ambos servidores) |
| DMARC | `_dmarc.litoralcafe.mx TXT "v=DMARC1; p=quarantine; rua=mailto:dmarc@litoralcafe.mx"` |

En el laboratorio estos registros los publica el unbound local de ben-coa-mail01 (`correo_linux_dns_lab`).

> El correo Windows (ben-cor-mail01, rol `correo_windows`, ADR 0003) documenta su parte en este mismo archivo
> en su PR; al integrar ambos se conservan las dos secciones.
