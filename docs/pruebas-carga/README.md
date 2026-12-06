# Pruebas de carga (U2): cuántos usuarios simultáneos aguanta cada servicio

Pedido de la ficha (sección 7, U2): *saber, antes de la temporada alta, cuántos usuarios
simultáneos aguanta cada servicio*. Issue #28; decisión de método en el
[ADR 0009](../adr/0009-pruebas-de-carga.md).

## Resultados (2026-12-05, entorno `dev`)

| Servicio | Usuarios simultáneos que aguanta | Rendimiento máximo | Qué se satura primero | Informe |
|---|---|---|---|---|
| Portal (nube-app01 + nube-db01) | **150** sin pausa; ≈ **2 000** personas navegando (un clic cada 10 s) | ≈ 193 peticiones/s | CPU de las dos VMs: el portal abre una conexión TLS nueva a PostgreSQL en cada petición | [portal.md](portal.md) |
| NAS (ben-coa-nas01) | **64** usuarios leyendo y guardando sin pausa | ≈ 5 400 operaciones de 64 KiB/s (≈ 340 MB/s) | La única vCPU (paridad del RAID 5) | [nas.md](nas.md) |
| Active Directory (ben-cor-dc01) | **≥ 200** (no se llegó al umbral) | ≈ 700–1 000 consultas LDAP/s según la corrida | Se aplana entre 100 y 200 usuarios. No es el generador (usa 0.3 núcleos): es el DC o el enlace Tailscale por relé hasta la laptop de BEN-COR | [ad.md](ad.md) |

Las dos corridas de cada servicio dan el mismo orden de magnitud (criterio del issue): de hecho
coinciden en la capacidad y difieren menos de 10 % en el rendimiento. En AD el rendimiento
máximo cambia entre sesiones (≈ 1 030 a las 19:45 y ≈ 730 a las 22:13) porque depende del enlace
Tailscale con la laptop de BEN-COR; la capacidad (≥ 200) no cambia.

### Qué le decimos a la Dirección

- **Portal y tienda**: con el tamaño actual (`Standard_B2ats_v2`) la temporada alta aguanta unas
  2 000 personas navegando a la vez antes de que una página tarde más de 1 s. Lo más barato para
  subirlo es que el portal reutilice conexiones a la base (un *pool*): hoy cada petición abre una
  conexión TLS nueva y eso gasta la mitad de la CPU de las dos VMs. Es código del orquestador
  (U7); va como recomendación en el PR.
- **NAS**: 64 personas trabajando con archivos al mismo tiempo, sin pausa, es mucho más que el
  personal de una planta; el límite es la vCPU, no los discos. Si crece, darle 2 vCPU.
- **AD**: no es un cuello de botella para el tamaño de BEN-COR.

## Cómo se mide

- Cada **usuario virtual** repite la operación **sin pausa** (peor caso). La carga sube por
  escalones (p. ej. 1, 5, 10, 25, 50, 100… usuarios), 20 s cada uno.
- Un escalón **se aguanta** si el p95 de la latencia está bajo el umbral y hay ≤ 1 % de errores.
  La capacidad es el último escalón que se aguanta (sin saltarse ninguno). Las latencias son solo
  de las operaciones exitosas; los errores se cuentan aparte.
- Se anota cuánta CPU usó el propio generador (columna del informe): si se acercara a 1 núcleo,
  el límite podría ser el generador (Python con hilos) y no el servicio.
- **Usuarios reales estimados** (solo web): ley de Little, `usuarios = op/s × (pausa + respuesta)`,
  con una pausa de 10 s entre clics.
- Antes de cargar, cada prueba corre la **verificación funcional** del servicio: no tiene sentido
  medir un servicio roto.
- Corte de seguridad (todos los servicios, también el NAS): si un escalón pasa de 5 veces el
  umbral o tiene muchos errores (20 % en web y LDAP; cualquier error de fio en el NAS), no se sube más.
- **NAS**: la prueba escribe en el mismo arreglo de los recursos y los respaldos. Antes de empezar
  revisa el espacio libre y solo corre los escalones cuyos archivos caben dejando 1 GiB libre
  (`carga_margen_mb`); si ni el primero cabe, no corre. `fio` se instala para la prueba y se
  desinstala al terminar si no estaba antes.

| Servicio | Operación | Umbral p95 | Por qué ese umbral |
|---|---|---|---|
| Portal | `GET` de `/api/lotes/<código>`, `/trazabilidad/lote/<código>` y `/tienda`, cada usuario con su conexión keep-alive | 1 000 ms | Una página que tarda más de 1 s ya se siente lenta |
| NAS | fio: lectura/escritura aleatoria de bloques de 64 KiB (70 % lecturas), sin caché, un archivo por usuario | 50 ms | Abrir un documento de 1 MiB son 16 bloques: tarda menos de 1 s |
| AD | Búsqueda LDAP anónima del rootDSE (lo primero que hace un equipo al iniciar sesión), cada usuario con su conexión | 500 ms | Iniciar sesión hace varias consultas; cada una debe ser rápida |

## Cómo se corre

Desde `hq-xal-ctl01` (o la máquina de un operador, con `-e entorno=dev --vault-password-file .vault_pass`):

```
ansible-playbook pruebas/carga-portal.yml     # make carga SERVICIO=portal
ansible-playbook pruebas/carga-nas.yml        # make carga SERVICIO=nas
ansible-playbook pruebas/carga-ad.yml         # make carga SERVICIO=ad
```

Cada corrida se guarda en `resultados/<servicio>-<fecha>.json` y regenera `<servicio>.md`, que
compara las dos últimas corridas. Se pueden cambiar los escalones o la duración con
`-e carga_escalones=... -e carga_duracion=...`.

## Limitaciones (lo que se le dice al auditor)

- En `dev` la carga del portal y de AD sale de la laptop de Abdel por Tailscale (≈ 70 ms a Azure,
  ≈ 100 ms a BEN-COR por relé DERP): la latencia incluye ese enlace. En `lan`/`final` sale de
  hq-xal-ctl01 y debe repetirse ahí.
- El NAS se mide **en el propio NAS** (disco y RAID), sin la red ni SMB: todavía no hay cuentas
  de Samba (llegan con el directorio, U5). El rendimiento depende del disco de la laptop anfitriona.
- Un usuario virtual sin pausa equivale a muchas personas reales: los números son un piso seguro.
- Las VMs de nube son *burstable* (serie B): con los créditos de CPU agotados rendirían menos.
- Correo (U3), LDAP e IdP (U5) se agregan cuando esos servicios entren a `main`.
