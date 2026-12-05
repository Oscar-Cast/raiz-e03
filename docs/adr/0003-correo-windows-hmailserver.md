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

## Convivencia con el correo Linux (#25) — propuesta a confirmar antes del #25
Los dos servidores atienden `litoralcafe.mx`. Para que ninguno falle SPF ni pierda correo:
- **MX:** `ben-coa-mail01` como principal (prioridad 10) y `ben-cor-mail01` como respaldo (20).
- **SPF:** autoriza a los dos (`v=spf1 mx a:ben-cor-mail01... -all`, o sus IPs públicas). Con
  `v=spf1 mx -all` y un solo MX, el otro servidor fallaría SPF.
- **Buzones:** cada servidor guarda los de su sitio (Córdoba en Windows, el resto en Linux). El que
  recibe correo para un buzón del otro sitio lo reenvía por la red interna (en hMailServer, una ruta
  para esas direcciones; en Postfix, un transporte). La red interna puede entregar sin autenticarse
  entre servidores, pero nunca hacer relay hacia fuera.
- Se registra en `docs/registro-ficha.md` cuando el equipo lo confirme.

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
- **Plan de salida:** si deja de recibir correcciones, los buzones pasan al correo Linux (#25), que
  ya lee las mismas cuentas del directorio; los registros DNS (MX, SPF, DKIM con la misma llave del
  vault, DMARC) no cambian. Los mensajes guardados se migran por IMAP (por ejemplo, con `imapsync`).
- La zona de laboratorio en el DC (`correo_dns_en_dc`) tapa los demás nombres públicos de
  `litoralcafe.mx` para quien use ese DNS; por eso está apagada por omisión.
