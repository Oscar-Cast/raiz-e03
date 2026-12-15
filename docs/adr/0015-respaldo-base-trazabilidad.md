# ADR 0015 — Respaldo de la base de trazabilidad a Blob (identidad administrada) y al NAS

- Estado: propuesto
- Fecha: 2026-12-11
- Autor: Oscar (orquestador)

## Contexto
El enunciado (sección 3, U4) pide un "respaldo automático de la base de datos de trazabilidad hacia
el NAS **y** hacia almacenamiento de objetos en la nube", con "un respaldo restaurado con éxito"
como evidencia (#74). La base (PostgreSQL 17) vive en nube-db01, en Azure. El NAS (ben-coa-nas01)
está en una laptop de BEN-COA, y la nube se apaga para ahorrar crédito.

## Decisión
- **Cuándo:** un temporizador de systemd en nube-db01 corre a diario, a las 01:30, con
  `Persistent=true`. Si la nube estaba apagada a esa hora, el respaldo corre al encenderla.
  `make respaldo-ahora` lo lanza en el momento.
- **Formato:** `pg_dump -Fc`. Antes de darlo por bueno se comprueba con `pg_restore --list`. Se
  quedan 7 copias en `/var/backups/trazabilidad`, con modo 0700.
- **Blob de Azure (Terraform):**
  - Cuenta `raize03nuberesp` (los nombres de cuenta no admiten guiones), contenedor `trazabilidad`.
  - Privada, **sin llaves compartidas** (`shared_access_key_enabled = false`, solo Entra ID), TLS 1.2.
  - Borrado suave de 7 días; ciclo de vida: a *cool* a los 7 días y se borra a los 30.
- **Cómo sube a Blob, sin secretos:** db01 tiene una **identidad administrada**
  (`raiz-e03-nube-db01-id`) con el rol *Storage Blob Data Contributor* **solo sobre ese
  contenedor**.
  - El script pide el token al servicio de metadatos de la VM (IMDS).
  - El token vive en un archivo temporal 0600 y nunca va en la línea de comandos.
  - No hay nada nuevo en el vault.
- **NAS (contrato con U4):** el mismo script copia el respaldo por SMB 3 cifrado a un recurso del NAS
  (`trazabilidad_respaldo_nas_recurso`), con una cuenta de servicio del vault. El recurso es
  `//ben-coa-nas01/respaldos-db` (#101, #113), **siempre por el nombre de Tailscale**: la VNet de
  Azure no tiene ruta a 10.10.0.0/16. Las versiones las guarda el rsnapshot del NAS (ADR 0004).
  - **La copia al NAS no es fatal.** El NAS vive en una laptop que puede estar apagada; eso no debe
    invalidar el respaldo de Blob ni disparar `RespaldoTrazabilidadViejo`. Se reintenta 4 veces
    cada 30 s (al encender la nube Tailscale tarda en conectar) y, si no se logra, se avisa en el
    registro y se sigue.
  - Métricas separadas: `raiz_respaldo_ultimo_exito_segundos` = local + Blob bien;
    `raiz_respaldo_nas_ultimo_exito_segundos` y `raiz_respaldo_nas_ok` = la copia al NAS. La alerta
    de la copia al NAS es un contrato con U1.
- **Prueba de restauración (`make respaldo-probar`):**
  - baja de **Blob** el respaldo más reciente (no el local, para probar la copia fuera de la VM);
  - lo restaura en una base temporal;
  - compara el número de lotes con la base viva;
  - borra la temporal e imprime el tiempo, que es el RTO de la base (#87).
- **Monitoreo:** cada corrida escribe `raiz_respaldo_ultimo_exito_segundos` en el textfile de
  node_exporter. La alerta de "más de 26 h sin respaldo" es de U1 (contrato con Abdel).

## Alternativas consideradas
- **Llave de la cuenta o SAS en el vault.** Funcionan, pero son un secreto más que rotar y que
  podría filtrarse. Con la identidad administrada, Azure entrega el token solo a esa VM.
- **`az storage blob upload`.** La CLI de Azure pesa cientos de MB en una VM de 1 GB. `curl` contra la
  API REST hace lo mismo.
- **pgBackRest o WAL-G** (respaldo continuo con PITR). Es más de lo que pide el caso para una base
  pequeña. El RPO de 24 h está documentado.
- **Que el NAS jale el respaldo por SSH.** Obligaría a darle al NAS una llave de acceso a db01. Es
  preferible que db01 empuje a un recurso de solo escritura.

## Consecuencias
- **Costo:** centavos al mes (LRS, unos MB) y ninguna licencia.
- **RPO de 24 h**, o desde el último encendido de la nube. **RTO:** el que mida `make respaldo-probar`
  (runbook).
- Si alguien compromete db01, puede escribir en el contenedor. Puede borrar, pero el borrado suave
  de 7 días lo cubre. Con más presupuesto: inmutabilidad (WORM) en el contenedor.
- `make destruir` borra también la cuenta y sus respaldos: la nube es de laboratorio. El respaldo
  que sobrevive a destruir la nube es el del NAS.
