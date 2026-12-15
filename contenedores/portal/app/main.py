"""Portal de trazabilidad de lotes y tienda en línea de Grupo Litoral Café (U7).

- /trazabilidad          búsqueda de lotes (lo que consulta el importador)
- /trazabilidad/lote/X   historia de un lote, del corte a la exportación
- /api/lotes/X           lo mismo en JSON
- /tienda                catálogo con existencias
- /salud                 estado de la app y de la base de datos (para monitoreo)

La conexión sale de DATABASE_URL. Las peticiones toman conexiones de un pool (psycopg_pool) en vez
de abrir una conexión TLS nueva a nube-db01 cada vez: en la prueba de carga de U2 (#48), abrirlas
costaba en db01 casi tanta CPU como la app. Tamaño con DB_POOL_MIN / DB_POOL_MAX.

Inicio de sesión con OIDC (realm litoralcafe, clientes `portal-trazabilidad` y `tienda`): ver
app/auth.py. Rutas con sesión:
- /trazabilidad/interno  vista interna de lotes (grupos ti, calidad-exportacion y planta-<sitio>)
- /tienda/cuenta         datos de la cuenta de quien compra
La consulta pública de lotes no pide sesión: es lo que usa el importador.
"""
import os
import secrets
import time
from contextlib import asynccontextmanager, contextmanager
from pathlib import Path

import psycopg
from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import HTMLResponse, JSONResponse
from fastapi.templating import Jinja2Templates
from starlette.concurrency import run_in_threadpool
from starlette.middleware.sessions import SessionMiddleware
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from app import auth

DATABASE_URL = os.environ["DATABASE_URL"]
DB_POOL_MIN = int(os.environ.get("DB_POOL_MIN", "2"))
DB_POOL_MAX = int(os.environ.get("DB_POOL_MAX", "10"))
plantillas = Jinja2Templates(directory=str(Path(__file__).parent / "plantillas"))

ESQUEMA = """
CREATE TABLE IF NOT EXISTS lotes (
    codigo        TEXT PRIMARY KEY,
    sitio         TEXT NOT NULL,
    finca         TEXT NOT NULL,
    variedad      TEXT NOT NULL,
    proceso       TEXT NOT NULL,
    altitud_m     INTEGER,
    fecha_cosecha DATE NOT NULL,
    peso_kg       NUMERIC(10,2) NOT NULL,
    estado        TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS eventos (
    id      SERIAL PRIMARY KEY,
    lote    TEXT NOT NULL REFERENCES lotes(codigo),
    fecha   TIMESTAMPTZ NOT NULL,
    sitio   TEXT NOT NULL,
    etapa   TEXT NOT NULL,
    detalle TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS productos (
    sku          TEXT PRIMARY KEY,
    nombre       TEXT NOT NULL,
    presentacion TEXT NOT NULL,
    precio_mxn   NUMERIC(10,2) NOT NULL,
    existencias  INTEGER NOT NULL,
    lote         TEXT REFERENCES lotes(codigo)
);
"""

# Datos de demostración (se cargan solo si la base está vacía). Sitios de la ficha:
# BEN-HUA beneficiado húmedo · BEN-COA beneficiado seco y bodega · BEN-COR tueste · HQ-XAL exportación.
LOTES = [
    ("LC-HUA-2026-001", "BEN-HUA", "Finca El Mirador", "Bourbon", "Lavado", 1350, "2026-01-12", 1840.50, "Exportado"),
    ("LC-HUA-2026-002", "BEN-HUA", "Finca La Joya", "Typica", "Honey", 1280, "2026-01-19", 960.00, "En bodega"),
    ("LC-COA-2026-003", "BEN-COA", "Finca Las Lomas", "Garnica", "Natural", 1200, "2026-02-03", 1210.75, "En tueste"),
]
EVENTOS = [
    ("LC-HUA-2026-001", "2026-01-12 07:30-06", "BEN-HUA", "Cosecha", "Corte selectivo de cereza madura; báscula de recepción 1 845 kg."),
    ("LC-HUA-2026-001", "2026-01-13 10:00-06", "BEN-HUA", "Beneficiado húmedo", "Despulpado, fermentación 36 h y lavado."),
    ("LC-HUA-2026-001", "2026-01-28 09:15-06", "BEN-COA", "Beneficiado seco", "Secado en patio a 11.5 % de humedad; trillado."),
    ("LC-HUA-2026-001", "2026-02-20 12:00-06", "HQ-XAL", "Exportación", "Contenedor a Hamburgo; certificado de origen emitido."),
    ("LC-HUA-2026-002", "2026-01-19 08:00-06", "BEN-HUA", "Cosecha", "Recepción en báscula 962 kg."),
    ("LC-HUA-2026-002", "2026-01-20 09:30-06", "BEN-HUA", "Beneficiado húmedo", "Proceso honey: despulpado sin lavado."),
    ("LC-HUA-2026-002", "2026-02-05 16:00-06", "BEN-COA", "Bodega", "Almacenado en sacos de yute, bodega 2."),
    ("LC-COA-2026-003", "2026-02-03 07:45-06", "BEN-COA", "Cosecha", "Cereza entera para proceso natural."),
    ("LC-COA-2026-003", "2026-02-25 11:00-06", "BEN-COR", "Tueste", "Perfil medio, 12 min; lote para tienda en línea."),
]
PRODUCTOS = [
    ("TL-BOU-250", "Bourbon lavado · Huatusco", "Grano tostado 250 g", 189.00, 42, "LC-HUA-2026-001"),
    ("TL-BOU-1K", "Bourbon lavado · Huatusco", "Grano tostado 1 kg", 640.00, 15, "LC-HUA-2026-001"),
    ("TL-GAR-250", "Garnica natural · Coatepec", "Molido medio 250 g", 175.00, 30, "LC-COA-2026-003"),
    ("TL-TYP-500", "Typica honey · Huatusco", "Grano tostado 500 g", 355.00, 0, "LC-HUA-2026-002"),
]


OPCIONES_CONEXION = {"row_factory": dict_row, "connect_timeout": 5}

# Se abre en el arranque (ciclo_de_vida), después de preparar la base. `check` descarta al
# prestarla una conexión que se cayó (p. ej. si PostgreSQL se reinició), así no hay que
# reiniciar el contenedor. Si todas están ocupadas, una petición espera hasta 5 s.
pool = ConnectionPool(
    DATABASE_URL,
    min_size=DB_POOL_MIN,
    max_size=DB_POOL_MAX,
    kwargs=OPCIONES_CONEXION,
    check=ConnectionPool.check_connection,
    timeout=5,
    open=False,
    name="portal",
)


@contextmanager
def conectar():
    """Conexión prestada del pool; al salir se confirma la transacción y se devuelve al pool."""
    with pool.connection() as c:
        yield c


def preparar_base(intentos: int = 30) -> None:
    """Crea el esquema y, si está vacía, carga los datos de demostración. Idempotente."""
    for intento in range(intentos):
        try:
            with psycopg.connect(DATABASE_URL, **OPCIONES_CONEXION) as c:
                c.execute(ESQUEMA)
                auth.preparar_tabla(c)
                if c.execute("SELECT count(*) AS n FROM lotes").fetchone()["n"] == 0:
                    with c.cursor() as cur:
                        cur.executemany("INSERT INTO lotes VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)", LOTES)
                        cur.executemany(
                            "INSERT INTO eventos (lote, fecha, sitio, etapa, detalle) VALUES (%s,%s,%s,%s,%s)", EVENTOS
                        )
                        cur.executemany("INSERT INTO productos VALUES (%s,%s,%s,%s,%s,%s)", PRODUCTOS)
            return
        except psycopg.OperationalError:
            if intento == intentos - 1:
                raise
            time.sleep(2)


@asynccontextmanager
async def ciclo_de_vida(_app: FastAPI):
    preparar_base()
    pool.open(wait=True, timeout=30)
    try:
        yield
    finally:
        pool.close()


app = FastAPI(title="Litoral Café · Trazabilidad y tienda", lifespan=ciclo_de_vida, docs_url=None, redoc_url=None)
# Sesión en una cookie firmada (sin estado en el contenedor). Sin SESION_SECRETO se usa uno al azar:
# las sesiones no sobreviven a un reinicio, pero nunca queda una clave fija en el código.
app.add_middleware(
    SessionMiddleware,
    secret_key=os.environ.get("SESION_SECRETO") or secrets.token_urlsafe(32),
    session_cookie="portal_sesion",
    max_age=8 * 3600,
    same_site="lax",
    https_only=os.environ.get("SESION_SEGURA", "false") == "true",
)


class CookieSeguraPorHttps:
    """Marca `Secure` la cookie de sesión en las respuestas que salen por HTTPS (#73).

    El portal tiene dos entradas: la URL pública (HTTPS, Caddy) y http://nube-app01 (Tailscale). Con
    SESION_SEGURA=true la cookie sería Secure siempre y la entrada por Tailscale no podría iniciar
    sesión; así es Secure justo donde hay HTTPS. En `final` SESION_SEGURA ya la marca siempre."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or scope.get("scheme") != "https":
            return await self.app(scope, receive, send)

        async def enviar(mensaje):
            if mensaje["type"] == "http.response.start":
                cabeceras = []
                for nombre, valor in mensaje.get("headers", []):
                    if (nombre.lower() == b"set-cookie" and valor.startswith(b"portal_sesion=")
                            and b"; secure" not in valor.lower()):
                        valor += b"; secure"
                    cabeceras.append((nombre, valor))
                mensaje = {**mensaje, "headers": cabeceras}
            await send(mensaje)

        await self.app(scope, receive, enviar)


# Se agrega después de SessionMiddleware, así que la envuelve y ve su Set-Cookie
app.add_middleware(CookieSeguraPorHttps)
app.include_router(auth.router)
auth.configurar(conectar)
plantillas.env.globals["oidc_habilitado"] = auth.HABILITADO


def lote_con_eventos(codigo: str):
    with conectar() as c:
        lote = c.execute("SELECT * FROM lotes WHERE codigo = %s", (codigo,)).fetchone()
        if lote is None:
            return None, []
        eventos = c.execute(
            "SELECT fecha, sitio, etapa, detalle FROM eventos WHERE lote = %s ORDER BY fecha", (codigo,)
        ).fetchall()
    return lote, eventos


@app.get("/", response_class=HTMLResponse)
def inicio(request: Request):
    return plantillas.TemplateResponse(request, "inicio.html")


@app.get("/trazabilidad", response_class=HTMLResponse)
def trazabilidad(request: Request, codigo: str = ""):
    with conectar() as c:
        lotes = c.execute(
            "SELECT codigo, sitio, finca, variedad, proceso, estado FROM lotes "
            "WHERE codigo ILIKE %s ORDER BY fecha_cosecha DESC",
            (f"%{codigo.strip()}%",),
        ).fetchall()
    return plantillas.TemplateResponse(request, "trazabilidad.html", {"lotes": lotes, "codigo": codigo})


@app.get("/trazabilidad/lote/{codigo}", response_class=HTMLResponse)
def detalle_lote(request: Request, codigo: str):
    lote, eventos = lote_con_eventos(codigo)
    if lote is None:
        raise HTTPException(status_code=404, detail="Lote no encontrado")
    return plantillas.TemplateResponse(request, "lote.html", {"lote": lote, "eventos": eventos})


@app.get("/api/lotes/{codigo}")
def api_lote(codigo: str):
    lote, eventos = lote_con_eventos(codigo)
    if lote is None:
        raise HTTPException(status_code=404, detail="Lote no encontrado")
    return {**lote, "eventos": eventos}


@app.get("/tienda", response_class=HTMLResponse)
def tienda(request: Request):
    with conectar() as c:
        productos = c.execute("SELECT * FROM productos ORDER BY nombre, precio_mxn").fetchall()
    return plantillas.TemplateResponse(request, "tienda.html", {"productos": productos})


def _lotes_internos():
    with conectar() as c:
        return c.execute(
            "SELECT l.codigo, l.sitio, l.finca, l.fecha_cosecha, l.peso_kg, l.estado, "
            "count(e.id) AS eventos, max(e.fecha) AS ultimo "
            "FROM lotes l LEFT JOIN eventos e ON e.lote = l.codigo "
            "GROUP BY l.codigo ORDER BY l.fecha_cosecha DESC"
        ).fetchall()


@app.get("/trazabilidad/interno", response_class=HTMLResponse)
async def trazabilidad_interna(request: Request):
    u = await auth.exigir_sesion(request, "trazabilidad")
    if not isinstance(u, dict):
        return u
    if not auth.es_interno(u):
        return plantillas.TemplateResponse(request, "prohibido.html", {"usuario": u}, status_code=403)
    lotes = await run_in_threadpool(_lotes_internos)
    return plantillas.TemplateResponse(request, "interno.html", {"usuario": u, "lotes": lotes})


@app.get("/tienda/cuenta", response_class=HTMLResponse)
async def cuenta(request: Request):
    u = await auth.exigir_sesion(request, "tienda")
    if not isinstance(u, dict):
        return u
    return plantillas.TemplateResponse(request, "cuenta.html", {"usuario": u})


@app.get("/salud")
def salud():
    try:
        with conectar() as c:
            c.execute("SELECT 1")
        return {"estado": "ok", "base_de_datos": "ok"}
    except psycopg.Error:
        return JSONResponse(status_code=503, content={"estado": "degradado", "base_de_datos": "sin conexión"})
