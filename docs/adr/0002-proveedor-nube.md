# ADR 0002 — Proveedor de nube: Azure for Students

- Estado: propuesto
- Fecha: 2026-11-30
- Autor: orquestador (zs24013043)

## Contexto
La U7 pide sacar la tienda en línea del freelance y publicar el portal de trazabilidad para el
importador (ficha, mapa de unidades). Ambos viven en el sitio NUBE (10.20.0.0/16) en dos hosts:
`nube-app01` (aplicación, 10.20.1.10) y `nube-db01` (base de datos, 10.20.2.10). La ficha (6.6)
deja libre el proveedor siempre que use créditos educativos y se justifique aquí, con nombres
`raiz-<equipo>-<sitio>-<recurso>` y las cinco etiquetas obligatorias.

Restricciones del equipo: nadie tenía cuenta de nube; el presupuesto es cero; todo debe poder
reconstruirse desde cero con `make nube-aplicar` (U8) y administrarse igual que las VMs locales
(Ansible por la tailnet, ADR 0001).

## Decisión
**Azure for Students**, a nombre del orquestador, administrada con Terraform (`azurerm` ~> 4.0)
desde `hq-xal-ctl01`:

- Región: `northcentralus`. La política de la suscripción solo permite westus2, brazilsouth,
  norwayeast, northcentralus y chilecentral (no `mexicocentral`); se eligió la más cercana a
  Veracruz de las que tienen el tamaño disponible.
- Grupo de recursos `raiz-e03-nube-rg`; VNet `raiz-e03-nube-vnet` 10.20.0.0/16 con subredes
  app 10.20.1.0/24, datos 10.20.2.0/24 y gestión 10.20.15.0/24.
- VMs `raiz-e03-nube-app01` y `raiz-e03-nube-db01`: Debian 13 (`Debian:debian-13:13-gen2`),
  `Standard_B2ats_v2` (x86, 2 vCPU, 1 GB; B1s, B1ms y B2s están restringidos en la suscripción;
  la cuota es de 6 vCPU y se usan 4), disco Standard HDD,
  IP privada fija de la ficha, **sin IP pública**; hostname interno `nube-app01`/`nube-db01`.
- Sin SSH desde internet: el NSG solo deja las reglas por omisión (niega lo que entra de internet).
  Las VMs se unen a la tailnet con `tag:raiz` mediante `az vm run-command` y login interactivo
  (`unir-tailscale.sh`), sin authkey guardada en ningún lado.
- Autenticación de Terraform con `az login --use-device-code`: no hay credenciales en el repo; el
  estado (`*.tfstate`) queda local en ctl01 y está en `.gitignore`.

## Alternativas consideradas
- **AWS Academy**: igual de válida para la ficha, pero requiere que el docente abra una clase e
  invite al equipo; los laboratorios de Learner Lab expiran por sesión y reinician credenciales,
  lo que complica Terraform.
- **GCP / Oracle Cloud free tier**: piden tarjeta de crédito para verificar la
  cuenta; Azure for Students no la pide.
- **Simular la nube con VMs locales**: gratis, pero no demuestra U7 (servicio público, escalar en
  temporada alta) ni consume nada del proveedor; el auditor pediría ver la nube real.

## Consecuencias
- (+) Sin tarjeta, verificación con el correo de la UV; el crédito alcanza el semestre.
- (+) Misma operación que lo local: `make ping ENTORNO=dev` y `make aplicar` llegan por Tailscale.
- (−) Costo (precio de lista, API pública de Azure, 2026-11-30, northcentralus): B2ats_v2 Linux
  US$ 0.0094/h ≈ US$ 6.86/mes y disco S4 (30 GB) US$ 1.54/mes, es decir ≈ US$ 8.40/mes por VM y
  **≈ US$ 16.80/mes las dos encendidas siempre** (≈ US$ 50 hasta el 2027-02-28, de US$ 100 de crédito).
  Se apagan (`az vm deallocate`) cuando no se usan y todo se borra con `make nube-destruir` al
  cierre; la etiqueta `expira=2027-02-28` marca la fecha límite.
- (−) Sin IP pública, `tienda.` y `trazabilidad.litoralcafe.mx` aún no se publican; se agregará una
  IP pública y reglas 80/443 en el PR del rol `portal`.
- (−) La salida a internet usa el *default outbound access* de Azure (sin NAT Gateway, que cuesta
  ~US$ 30/mes). Es válido para laboratorio, no para producción.
- (−) La cuenta depende de una persona (riesgo de continuidad, como el freelance del caso): si el
  orquestador pierde acceso, se reconstruye con `make nube-aplicar` en otra suscripción.
