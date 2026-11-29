# ADR 0002 — Servidor de correo Windows: hMailServer

- Estado: propuesto
- Fecha: 2026-11-29
- Autor: Fátima

## Contexto
U3: la factura a un cliente europeo llega a spam porque sale de un dominio personal. BEN-COR es el
ancla Windows del curso, así que `ben-cor-mail01` (Windows Server 2025) debe dar correo propio de
`litoralcafe.mx` con SPF, DKIM (selector `raiz2026`) y DMARC. La VM corre en una laptop con 16 GB
de RAM compartidos con el DC, así que tiene 3 GB. Todo debe reconstruirse con Ansible.

## Decisión
Usar **hMailServer 5.7.2** (código abierto, x64, versión estable de noviembre de 2026):
- buzones con SMTP/IMAP y firma DKIM propia;
- se instala sin interfaz (`/VERYSILENT /ADMINPASSWORD=`) y se configura completo por su API COM
  desde PowerShell, así que el rol es idempotente;
- autentica los buzones contra Active Directory: una baja en `ad.litoralcafe.mx` corta también el
  correo (incidente de U5);
- el instalador se descarga del release oficial y se verifica por SHA-256.

## Alternativas consideradas
- **Exchange Server SE**: pide 8 GB de RAM o más y licencia; no cabe en el laboratorio.
- **SMTP Server de IIS**: deprecado, solo reenvía, sin buzones ni DKIM.
- **MailEnable Standard**: gratuito pero con DKIM limitado y configuración casi toda gráfica,
  difícil de automatizar.

## Consecuencias
- Costo: $0 en licencias.
- Quién más lo entiende: hMailServer es común en pymes Windows; su API está documentada en su
  repositorio y el rol la usa de forma explícita.
- Para el auditor: el correo sale firmado con DKIM y alineado con SPF/DMARC; las cuentas se
  controlan desde AD.
- Riesgo: es un proyecto comunitario pequeño. Mitigación: versión fijada por hash y actualización
  revisada en PR.
