# ADR 0003 — Servidor de correo Windows: hMailServer

- Estado: propuesto
- Fecha: 2026-12-05
- Autor: Fátima

## Contexto
U3: la factura a un cliente europeo llega a spam porque sale de un dominio personal. BEN-COR es el
ancla Windows del curso, así que `ben-cor-mail01` (Windows Server 2025) debe dar correo propio de
`litoralcafe.mx` con SPF, DKIM (selector `raiz2026`) y DMARC. La VM corre en una laptop con 16 GB
de RAM compartidos con el DC, así que tiene 3 GB. Todo debe reconstruirse con Ansible.

## Decisión
Usar **hMailServer 5.7.2** (código abierto, x64, versión estable de noviembre de 2026):
- buzones con SMTP/IMAP y firma DKIM propia;
- se instala sin interfaz (`/VERYSILENT /ADMINPASSWORD=`, **sin `/LOG`**) y se configura completo
  por su API COM desde PowerShell, así que el rol es idempotente;
- autentica los buzones contra Active Directory: una baja en `ad.litoralcafe.mx` corta también el
  correo (incidente de U5);
- TLS obligatorio para clientes (STARTTLS en 587 y 143) y relay cerrado por rangos de seguridad;
- el instalador se descarga del release oficial y se verifica por SHA-256.

**Origen del hash:** `7aeba848…92ed3f` es el `digest` que la API de GitHub publica para el asset
`hMailServer-5.7.2-B3164-x64.exe` del release `hMailServer-5.7.2-b3164`
(`gh api repos/hmailserver/hmailserver/releases/latest`). Al actualizar se toma de ahí y se revisa
en el PR.

## Convivencia con el correo Linux (#25/#47): reparto por sitio
Decisión del orquestador (revisión del #47), a partir de la propuesta de este ADR:
- **Un solo MX:** `mail.litoralcafe.mx` → ben-coa-mail01 (Linux), como dice la ficha 6.4.
  ben-cor-mail01 **no** es MX de respaldo: hMailServer no puede reenviar de forma limpia "todo lo
  que no es de Córdoba" dentro del mismo dominio (las rutas son por dominio completo y un catch-all
  hacia una dirección del mismo dominio vuelve a caer aquí), así que un MX 20 perdería o rebotaría
  correo de los demás sitios.
- **Buzones:** ben-cor-mail01 solo tiene los de **Córdoba** (cuentas de AD). Los demás, `ti@`,
  `postmaster@`, `dmarc@`, `abuse@` y la cuenta de envío `monitoreo@` viven en el correo Linux.
- **Entrega:** el correo para Córdoba entra por el MX y Postfix lo reenvía aquí con STARTTLS. Solo
  ben-coa-mail01 (su IP de la ficha y su IP de Tailscale) entrega sin autenticarse; el resto de
  10.10.0.0/16 debe autenticarse para usar una dirección `@litoralcafe.mx`. Nadie hace relay hacia fuera.
- **SPF:** `v=spf1 mx ip4:10.10.49.11 -all`: el MX y este servidor, que envía el correo de Córdoba.
  Los dos firman con la misma llave DKIM (`raiz2026`).
- Contrato único en `docs/contratos/correo.md`; registro en `docs/registro-ficha/u3-correo.md`.

## Alternativas consideradas
- **Exchange Server SE**: pide 8 GB de RAM o más y licencia; no cabe en el laboratorio.
- **SMTP Server de IIS**: deprecado, solo reenvía, sin buzones ni DKIM.
- **MailEnable Standard**: gratuito pero con DKIM limitado y configuración casi toda gráfica,
  difícil de automatizar.

## Consecuencias
- Costo: $0 en licencias.
- Quién más lo entiende: hMailServer es común en pymes Windows; su API está documentada en su
  repositorio y el rol la usa de forma explícita.
- Para el auditor: el correo sale firmado con DKIM (evidencia en el PR #36), las contraseñas solo
  viajan cifradas y las cuentas se controlan desde AD.
- **Riesgo de mantenimiento:** es un proyecto comunitario pequeño, con pocos mantenedores; tuvo años
  sin versiones y en 2026 publicó correcciones de seguridad importantes. Mitigación: versión fijada
  por hash, revisión de los releases en cada PR y monitoreo de su repositorio.
- **Plan de salida:** si deja de recibir correcciones, los buzones de Córdoba pasan al correo Linux
  (#47), que ya es el MX y lee las mismas personas del directorio; los registros DNS (MX, SPF, DKIM con la misma llave del
  vault, DMARC) no cambian. Los mensajes guardados se migran por IMAP (por ejemplo, con `imapsync`).
- La zona de laboratorio en el DC (`correo_dns_en_dc`) tapa los demás nombres públicos de
  `litoralcafe.mx` para quien use ese DNS; por eso está apagada por omisión.
