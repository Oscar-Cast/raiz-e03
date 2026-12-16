# Entregables finales (sección 7 del enunciado, issue #79)

| # | Entregable | Dónde | Estado |
|---|---|---|---|
| 1 | Repositorio con todo el código (aprovisionamiento, configuración, contenedores, pruebas) | Este repositorio | Listo |
| 2 | ADR por capa (mínimo 4) | Aprovisionamiento [0016](adr/0016-capa-aprovisionamiento.md) · Configuración [0017](adr/0017-capa-configuracion.md) · Contenedores [0018](adr/0018-capa-contenedores.md) · Nube [0002](adr/0002-proveedor-nube.md) (+ [0014](adr/0014-portal-publico-https.md), [0015](adr/0015-respaldo-base-trazabilidad.md)) · por servicio: 0001–0013 en [`adr/`](adr/) | Listo (0018 pendiente de firma de Abdel) |
| 3 | Diagrama lógico y de red | [`arquitectura.md`](arquitectura.md) | Listo |
| 4 | Ficha técnica as-built | [`as-built.md`](as-built.md) | Listo |
| 5 | Informe de rendimiento con correlación con el monitoreo | [`pruebas-carga/`](pruebas-carga/README.md) | Listo (Abdel) |
| 6 | Runbook con RTO medido por componente | [`runbook.md`](runbook.md#rto-por-componente-87) | Listo; faltan los RTO marcados "por medir" |
| 7 | Video sin cortes de la construcción desde vacío hasta el tablero en verde | H2 (HQ + BEN-COA + nube, 21 min 33 s) y video final: [carpeta de videos](https://drive.google.com/drive/folders/1zlul2CaFuCgP8GapGm7clOlEa-u8JqKE?usp=sharing) | Listo |
| 8 | Evidencia de costos y destrucción de la nube | [`costos.md`](costos.md) | Falta la captura de *Cost analysis* y el `make destruir` final |
| 9 | Declaración de uso de fuentes e IA | [`declaracion-ia.md`](declaracion-ia.md) | Falta la parte de Fátima y Abdel |
| — | Evidencia de que no hay secretos en el historial | [`evidencias/secretos.md`](evidencias/secretos.md) | Listo (0 hallazgos) |
| — | Guía de la defensa (simulacro, preguntas, acceso al correo) | [`defensa.md`](defensa.md) | Listo |

## Videos

| Video | Qué muestra | Duración real | Enlace |
|---|---|---|---|
| H2 | `make crear ENTORNO=dev LIMITE='hq_xal:ben_coa:nube'` desde la nube vacía hasta "Listo" | 21 min 33 s | [carpeta de videos](https://drive.google.com/drive/folders/1zlul2CaFuCgP8GapGm7clOlEa-u8JqKE?usp=sharing) |
| Final | `make crear` con todos los sitios (Windows desde el clon de la imagen base) + tablero en verde + portal HTTPS | 9 min 44 s (editado y acelerado; la corrida real del 15-dic tomó varias horas por los arreglos #134, #135 y #136) | [carpeta de videos](https://drive.google.com/drive/folders/1zlul2CaFuCgP8GapGm7clOlEa-u8JqKE?usp=sharing) |
