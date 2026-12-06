# Contrato: correo de litoralcafe.mx (Fátima)

Sin secretos: las contraseñas viven en el vault (`<SECRETO>` en los ejemplos).

## Reparto por sitio (ADR 0003 y ADR 0007)
| | ben-coa-mail01 (Linux, rol `correo_linux`, #47) | ben-cor-mail01 (Windows, rol `correo_windows`, #36) |
|---|---|---|
| Papel | **MX único** (`MX 10 mail.litoralcafe.mx`) | Buzones de **Córdoba** |
| Buzones | Todas las personas del LDAP **excepto `ou=cordoba`** | Solo las personas de Córdoba (cuentas de AD) |
| Correo para Córdoba | Lo reenvía a ben-cor-mail01 por SMTP con STARTTLS | Lo recibe solo de ben-coa-mail01 |
| `ti@`, `postmaster@`, `dmarc@`, `abuse@` | **Aquí** | — |
| Cuenta de envío `monitoreo@` | **Aquí** | — |

Un solo MX, como dice la ficha 6.4: hMailServer no puede reenviar de forma limpia "todo lo que no
es de Córdoba" dentro del mismo dominio, así que ben-cor-mail01 no recibe correo de internet.

## Registros DNS
| Registro | Valor |
|---|---|
| MX | `litoralcafe.mx. MX 10 mail.litoralcafe.mx.` |
| A | `mail.litoralcafe.mx. A 10.10.17.11` (ben-coa-mail01) |
| SPF | `v=spf1 mx ip4:10.10.49.11 -all` (el MX y ben-cor-mail01, que envía lo de Córdoba) |
| DKIM | `raiz2026._domainkey.litoralcafe.mx TXT "v=DKIM1; k=rsa; p=..."` (misma llave en ambos servidores) |
| DMARC | `_dmarc.litoralcafe.mx TXT "v=DMARC1; p=quarantine; rua=mailto:dmarc@litoralcafe.mx"` |

## Enviar correo y alertas
| Dato | Valor |
|---|---|
| Servidor | `mail.litoralcafe.mx:587` (ben-coa-mail01; en `dev`, `ben-coa-mail01` por Tailscale) |
| Seguridad | **STARTTLS obligatorio + AUTH**; sin TLS no se ofrece AUTH |
| Usuario | La dirección completa (`<uid>@litoralcafe.mx`) y la contraseña del directorio |
| Remitente | Solo la dirección propia |
| Alertas | Se envían **a** `ti@litoralcafe.mx` (miembros del grupo LDAP `ti`) |

Cuenta de servicio para el monitoreo (hq-xal-mon01, #43/#44): `monitoreo@litoralcafe.mx`, contraseña
en `vault_correo_monitoreo_password`.

```yaml
# Alertmanager
smtp_smarthost: mail.litoralcafe.mx:587
smtp_require_tls: true
smtp_auth_username: monitoreo@litoralcafe.mx
smtp_auth_password: <SECRETO>
smtp_from: monitoreo@litoralcafe.mx
# to: ti@litoralcafe.mx
```

## Leer correo (IMAP, puerto 143 con STARTTLS obligatorio)
| Personas de | Servidor | Usuario |
|---|---|---|
| Xalapa, Coatepec, Huatusco y demás | ben-coa-mail01 | `<uid>@litoralcafe.mx` (contraseña del LDAP) |
| Córdoba | ben-cor-mail01 | `<uid>@litoralcafe.mx` (cuenta de AD `LITORAL\<uid>`) |

## Listas y alias (solo en ben-coa-mail01)
| Dirección | Llega a | Cómo se cambia |
|---|---|---|
| `ti@litoralcafe.mx` | Miembros del grupo LDAP `ti` | Grupo `ti` en `ldap_grupos` del rol `ldap` |
| `<grupo>@litoralcafe.mx` | Miembros de cualquier grupo de `ou=grupos` | Igual que arriba |
| `postmaster@`, `dmarc@`, `abuse@` | Ver `correo_linux_alias` | Rol `correo_linux` |

## Certificados (laboratorio, autofirmados)
- ben-coa-mail01: `/etc/ssl/correo/mail.crt` (SAN `mail.litoralcafe.mx`, su nombre y 10.10.17.11).
- ben-cor-mail01: `configuracion/correo/correo_windows/files/mail.litoralcafe.mx.crt` (SAN
  `ben-cor-mail01`, su FQDN interno y 10.10.49.11).

¿Tu servicio necesita otra cuenta o lista? Abre un issue "Contrato entre servicios".
