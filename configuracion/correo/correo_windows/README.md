# Rol `correo_windows` (U3 · ben-cor-mail01)

Correo de **`litoralcafe.mx`** con **hMailServer 5.7.2** (ver ADR 0003). Responde al incidente
de U3: la factura a un cliente europeo llega a spam porque sale de un dominio personal.

## Qué hace
1. Apunta el DNS del adaptador `Puente-ficha` al DC y une la VM a `ad.litoralcafe.mx`.
2. Descarga el instalador oficial (verificado por SHA-256) y lo instala sin interfaz.
3. Abre en el firewall SMTP (25), envío (587) e IMAP (143) para los perfiles dominio y privado.
4. Configura por la API COM de hMailServer:
   - nombre SMTP `mail.litoralcafe.mx`;
   - dominio `litoralcafe.mx` con firma **DKIM** (selector `raiz2026`, RSA SHA-256, relaxed/relaxed);
   - buzones de `correo_buzones` **autenticados contra AD** (`LITORAL\<uid>`): si la cuenta se
     deshabilita en AD, el buzón deja de aceptar inicio de sesión;
   - relay de salida opcional (`correo_relay_*`).
5. Opcional (`correo_dns_en_dc: true`, solo laboratorio): crea la zona `litoralcafe.mx` en el DC
   con A, MX, SPF, DKIM y DMARC.

## Registros DNS públicos que hay que publicar
| Nombre | Tipo | Valor |
|---|---|---|
| `litoralcafe.mx` | MX | `10 mail.litoralcafe.mx.` |
| `mail.litoralcafe.mx` | A | IP pública del servidor de correo |
| `litoralcafe.mx` | TXT | `v=spf1 mx -all` |
| `raiz2026._domainkey.litoralcafe.mx` | TXT | `v=DKIM1; k=rsa; p=<llave pública>` |
| `_dmarc.litoralcafe.mx` | TXT | `v=DMARC1; p=quarantine; rua=mailto:dmarc@litoralcafe.mx` |

La llave pública se obtiene de la privada del vault:
`ansible-vault view ... | openssl rsa -pubout -outform DER | base64 -w0`.

## Secretos (vault)
| Variable | Uso |
|---|---|
| `vault_correo_hmail_admin_password` | Contraseña de administración de hMailServer |
| `vault_correo_dkim_privada` | Llave privada RSA 2048 de DKIM (PEM) |
| `vault_ad_admin_password` | Unir la VM al dominio |
| `vault_correo_relay_password` | Solo si se usa relay |

Generar la llave DKIM (una sola vez, en el nodo de control) y pegarla con `make vault-editar`:
`openssl genrsa 2048`.

## Probar
```
make lint
make probar LIMITE=ben-cor-mail01   # dos veces; la segunda con changed=0
```
Requiere que `active_directory` ya se haya aplicado en ben-cor-dc01.
