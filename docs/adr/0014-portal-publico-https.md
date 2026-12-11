# ADR 0014 — Portal público por HTTPS con IP pública de Azure y Caddy

- Estado: propuesto
- Fecha: 2026-12-11
- Autor: Oscar (orquestador)

## Contexto
El enunciado (sección 3, U7) pide como evidencia una **URL pública funcional con HTTPS**, un
diagrama de la conexión y reglas de red mínimas (#73). Hasta ahora el portal era
`http://nube-app01` y solo se veía por Tailscale (ADR 0002). No controlamos `litoralcafe.mx`, así
que no podemos publicar `trazabilidad.litoralcafe.mx` con un certificado válido.

## Decisión
- **Terraform** (`aprovisionamiento/nube/main.tf`, variable `portal_publico`, por omisión `true`):
  - una IP pública Standard estática **solo para nube-app01** (`raiz-e03-nube-app01-pip`), con el
    nombre DNS de Azure `raiz-e03-trazabilidad.northcentralus.cloudapp.azure.com`;
  - dos reglas de entrada en el NSG, ambas desde `Internet` y **solo hacia 10.20.1.10**: 443
    (HTTPS) y 80 (reto HTTP-01 de Let's Encrypt y redirección a HTTPS).
  - SSH, PostgreSQL y nube-db01 siguen sin entrada desde internet; se administran por Tailscale.
- **Ansible** (rol `portal`): **Caddy** (`caddy:2.11.9`) entra al mismo Compose como proxy inverso.
  - Obtiene y renueva el certificado de Let's Encrypt **sin mandar correo ni datos personales**.
  - El contenedor del portal ya no publica puertos.
  - Por HTTP (`:80`) sirve el portal **solo** a Tailscale (100.64.0.0/10), a la VNet y al propio
    host. Ahí siguen funcionando `http://nube-app01`, el monitoreo y las verificaciones.
  - Cualquier otro origen recibe un 301 a HTTPS.
  - Los certificados viven en `/opt/portal/caddy/data`.
- **Verificación**: el rol comprueba desde ctl01, como un visitante de internet, que
  `https://<nombre>/salud` responde con un certificado válido y que `http://` redirige a HTTPS (308).

```
Internet ──443/80──▶ NSG (solo → 10.20.1.10) ──▶ nube-app01: Caddy ──▶ portal:8080 ──5432──▶ nube-db01
Tailscale (100.64/10) ──80──▶ nube-app01: Caddy ──▶ portal:8080        (SSH y 5432 solo por Tailscale)
```

## Alternativas consideradas
- **Tailscale Funnel.** Da HTTPS válido sin abrir puertos. Lo descartamos porque se activa en la
  consola de Tailscale (`nodeAttrs`), fuera del código, y depende del nombre de nuestra tailnet.
  Tampoco deja reglas de red que mostrar al auditor.
- **Azure Application Gateway o Front Door.** Hacen lo mismo, pero cuestan decenas de dólares al
  mes y tardan en crearse. Es excesivo para dos VMs B2ats.
- **`trazabilidad.litoralcafe.mx` con certificado autofirmado.** No es "HTTPS funcional" para un
  visitante, porque el navegador lo rechaza, y no controlamos ese DNS.

## Consecuencias
- **Costo:** una IP pública Standard estática cuesta unos 3.6 USD al mes y se cobra aunque las VMs
  estén apagadas. Desaparece con `make destruir`.
- **Let's Encrypt** limita a 5 certificados idénticos por semana. Cada `make destruir` + `make crear`
  pide uno nuevo, porque el certificado vive en la VM. Evitar más de 4 reconstrucciones completas
  de la nube por semana. Para ensayos sin internet público, `-e portal_fqdn_publico=` desactiva
  la publicación en Ansible y `-var portal_publico=false` en Terraform.
- **Al aplicarlo por primera vez** cambia la dirección de salida de nube-app01, porque pasa de la salida
  por omisión de Azure a la IP pública. Eso corta Tailscale **unos 2 minutos**, hasta que se reconecta.
  No aplicarlo durante una demo.
- **Superficie expuesta:** solo 80 y 443 de nube-app01. El portal ya corría como usuario sin
  privilegios, `read_only`, con `no-new-privileges`. Caddy va igual, además con `cap_drop: ALL`.
- **Login desde la URL pública (pendiente, contrato con U5):** las páginas públicas de trazabilidad
  funcionan para cualquiera. El inicio de sesión necesita dos cosas:
  - que el IdP registre la URL pública como redirect URI;
  - un navegador que llegue a `sso.litoralcafe.mx`, que hoy solo se ve por Tailscale.
- **Para el auditor:** "Internet solo llega a 443/80 de una VM; todo lo demás, por Tailscale."
