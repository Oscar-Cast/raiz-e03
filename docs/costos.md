# Costos y evidencia de destrucción de la nube

## Costo mensual estimado (precio de lista de Azure, northcentralus, USD)

| Recurso | Cantidad | Precio | Al mes (encendido 24/7) | Fuente |
|---|---|---|---|---|
| VM `Standard_B2ats_v2` (Linux) | 2 | US$ 0.0094/h | US$ 13.72 | ADR 0002 |
| Disco del SO Standard HDD S4 (30 GB) | 2 | US$ 1.54/mes | US$ 3.08 | ADR 0002 |
| IP pública Standard estática | 1 | ≈ US$ 0.005/h | ≈ US$ 3.60 | ADR 0014 |
| Blob LRS (respaldos, unos MB) | 1 | centavos | < US$ 0.10 | ADR 0015 |
| **Total encendido siempre** | | | **≈ US$ 20.50/mes** | |

- Con la nube **apagada** (`make nube-apagar`, *deallocate*) solo se cobran discos, IP pública y Blob:
  **≈ US$ 6.80/mes**.
- Crédito: Azure for Students, US$ 100. El uso real del semestre se consulta en el portal de Azure
  (*Cost Management → Cost analysis*, grupo `raiz-e03-nube-rg`). Agregar aquí la captura al cierre.
- Lo local (VMs en las laptops, Tailscale plan personal, software libre, Windows Server de
  evaluación) cuesta US$ 0.

## Cómo se controló el gasto

- Etiqueta `expira=2027-02-28` en todos los recursos.
- Botón para apagar y encender (`scripts\nube.cmd`, `make nube-apagar` / `make nube-encender`, #85).
- Sin NAT Gateway (≈ US$ 30/mes): las VMs salen a internet con el acceso de salida por omisión.
- Tamaño mínimo disponible en la suscripción (B1s, B1ms y B2s están restringidos).

## Evidencia de destrucción (condición de aprobación 3)

`make destruir` deja un registro en `~/raiz-crear/<fecha>-destruir.log` en hq-xal-ctl01, que termina
con la comprobación de que el grupo ya no existe:

```
Comprobación: ¿existe el grupo raiz-e03-nube-rg? false
```

| Fecha | Registro | Resultado |
|---|---|---|
| 2026-12-10 ~23:10 | Antes del H2 (respaldo del estado en `~/respaldo-h2/`) | Grupo eliminado |
| 2026-12-11 08:34 | `20261211-083407-destruir.log` (antes del video final) | `¿existe el grupo raiz-e03-nube-rg? false` |
| Al cierre del proyecto | `make destruir` final | Pendiente: copiar aquí la última línea |
