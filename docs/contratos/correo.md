# Contrato: correo (Fátima)

Correo de `litoralcafe.mx`. Hoy lo da `ben-cor-mail01` (hMailServer, rol `correo_windows`, #36);
el reparto con el correo Linux (#25) está propuesto en el ADR 0003. Sin secretos: las contraseñas
están en el vault.

## Servidor de entrega
| Dato | Valor |
|---|---|
| Servidor | `ben-cor-mail01` (10.10.49.11 en `lan`; nombre de Tailscale en `dev`) |
| Envío autenticado | Puerto **587**, **STARTTLS obligatorio** (sin TLS no se ofrece AUTH: `530 Must issue STARTTLS first`) |
| Entre servidores | Puerto 25, STARTTLS opcional |
| Lectura (IMAP) | Puerto 143, STARTTLS obligatorio |
| Certificado | Autofirmado de laboratorio para `mail.litoralcafe.mx` (SAN `ben-cor-mail01`, `ben-cor-mail01.int.litoralcafe.mx`, 10.10.49.11): `configuracion/correo/correo_windows/files/mail.litoralcafe.mx.crt`. Usarlo como CA de confianza |
| Redes con acceso | 10.10.0.0/16 y Tailscale (el firewall rechaza las demás) |
| Relay hacia fuera | Solo autenticado; nadie hace relay de externo a externo |

## Buzones y listas
| Dirección | Tipo | Destino |
|---|---|---|
| `ti@litoralcafe.mx` | Lista (solo acepta correo autenticado) | `turibe@` por ahora; se agregan las personas de TI cuando estén en AD |
| `dmarc@litoralcafe.mx`, `postmaster@litoralcafe.mx` | Alias | `turibe@` (provisional) |
| `<uid>@litoralcafe.mx` | Buzón de una persona de AD | Inicia sesión con su cuenta `LITORAL\<uid>` |

## Cuentas de servicio
| Servicio | Cuenta | Para qué | Contraseña en el vault |
|---|---|---|---|
| Monitoreo (hq-xal-mon01, #43) | `monitoreo@litoralcafe.mx` (local, no de AD) | Enviar alertas a `ti@` por 587 con STARTTLS | `vault_correo_monitoreo_password` |

Ejemplo para Alertmanager: `smarthost: ben-cor-mail01:587`, `auth_username: monitoreo@litoralcafe.mx`,
`require_tls: true`, `tls_config.ca_file: <mail.litoralcafe.mx.crt>`, `to: ti@litoralcafe.mx`.

¿Tu servicio necesita otra cuenta o lista? Abre un issue "Contrato entre servicios"; se agrega en
`correo_cuentas_locales` o `correo_listas` del rol, con su clave del vault.
