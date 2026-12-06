# Registro de datos nuevos · U3 · Correo (Linux y Windows)

Dueño: Fátima. Ver las reglas en [`../registro-ficha.md`](../registro-ficha.md).

| Dato | Valor | Motivo |
|---|---|---|
| Secretos nuevos en el vault | `vault_correo_hmail_admin_password` y `vault_correo_dkim_privada` (los usa el rol `correo_windows`, #10) | Las requiere el rol de correo Windows |
| Servidor de correo Windows | hMailServer 5.7.2 en ben-cor-mail01; 25 (STARTTLS opcional), 587 y 143 (STARTTLS obligatorio); POP3 apagado; firewall solo 10.10.0.0/16 y Tailscale | Ver ADR 0003 |
| Reparto del correo por sitio | MX único `mail.litoralcafe.mx` → ben-coa-mail01 (Linux), con los buzones de todos menos Córdoba; ben-cor-mail01 solo tiene los de Córdoba y los recibe de ben-coa-mail01. `ti@`, `postmaster@`, `dmarc@`, `abuse@` y `monitoreo@` solo en Linux | Decisión del orquestador (#47); ADR 0003 y 0007 |
| Políticas de correo de litoralcafe.mx | SPF `v=spf1 mx ip4:10.10.49.11 -all` (los dos servidores envían); DMARC `p=quarantine`, informes a `dmarc@litoralcafe.mx`; DKIM RSA 2048 SHA-256, selector `raiz2026` en ambos | Que el correo de la empresa no caiga en spam (U3) |
| Certificado TLS del correo Windows (laboratorio) | Autofirmado para `mail.litoralcafe.mx` (SAN ben-cor-mail01, su FQDN interno y 10.10.49.11), en `configuracion/correo/correo_windows/files/mail.litoralcafe.mx.crt`; llave `vault_correo_tls_clave` | Cifrar SMTP AUTH e IMAP |
| Secretos nuevos del correo | `vault_correo_tls_clave` (llave TLS de ben-cor-mail01); `vault_correo_monitoreo_password` (cuenta de envío `monitoreo@`, la usa el correo Linux, #47) | Contrato #44 y TLS del correo Windows |
