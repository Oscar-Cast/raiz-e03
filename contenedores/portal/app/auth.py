"""Inicio de sesión con OIDC contra el IdP de la ficha (Keycloak, realm `litoralcafe`, #24).

Un cliente OIDC por aplicación (ficha 6.5): el portal de trazabilidad usa `portal-trazabilidad` y la
tienda usa `tienda`, aunque las sirva la misma app. Una sesión abierta con un cliente **no** sirve
para la otra aplicación: se pide el token del cliente correcto (con el SSO del IdP no se vuelve a
escribir la contraseña). Flujo Authorization Code con PKCE S256 y secreto del cliente
(docs/contratos/oidc.md).

Sesiones: la cookie solo lleva un identificador al azar; los tokens viven en la tabla `sesiones` de
PostgreSQL. Cada SESION_REVALIDAR_S (5 min) el portal renueva el token con el IdP: si la cuenta se
dio de baja, venció (tmp-) o su sesión se cerró en el IdP (#42), el IdP lo rechaza y la sesión del
portal se borra. Así una baja pierde el acceso en minutos, no al caducar la cookie.

Configuración (variables de entorno, las escribe el rol `portal`):
- OIDC_EMISOR                       https://sso.litoralcafe.mx/realms/litoralcafe
- OIDC_CA                           certificado del IdP (autofirmado) para validar TLS
- OIDC_<APP>_ID / _SECRETO / _REDIRECT / _SALIDA   por aplicación (TRAZABILIDAD, TIENDA).
  _REDIRECT y _SALIDA aceptan varias URL separadas por comas, una por cada entrada al portal (p. ej.
  la URL pública por HTTPS y http://nube-app01 por Tailscale, #73). Se usa la del mismo origen
  (esquema y host) por el que llegó la petición; si ninguna coincide, la primera.
- SESION_SECRETO, SESION_SEGURA     firma de la cookie y si exige HTTPS

Sin OIDC_EMISOR el portal funciona igual que antes, solo sin inicio de sesión.
"""
import os
import secrets
import ssl
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Callable
from urllib.parse import urlencode, urlsplit

import httpx
from authlib.integrations.starlette_client import OAuth, OAuthError
from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import RedirectResponse
from psycopg.types.json import Jsonb
from starlette.concurrency import run_in_threadpool

EMISOR = os.environ.get("OIDC_EMISOR", "")
HABILITADO = bool(EMISOR)

SESION_DURACION = timedelta(hours=8)      # tope absoluto de una sesión del portal
SESION_REVALIDAR_S = int(os.environ.get("SESION_REVALIDAR_S", "300"))

# Grupos del directorio (ficha 6.5) que pueden ver la vista interna de trazabilidad
GRUPOS_INTERNOS = {"ti", "calidad-exportacion"}
PREFIJO_PLANTA = "planta-"

# Guarda refresh_token en claro: solo el usuario `portal` (dueño de la base en nube-db01) debe poder
# leer esta tabla. Si algún día se agrega otro usuario de PostgreSQL, no se le da acceso a `sesiones`.
ESQUEMA_SESIONES = """
CREATE TABLE IF NOT EXISTS sesiones (
    id            TEXT PRIMARY KEY,
    app           TEXT NOT NULL,
    usuario       JSONB NOT NULL,
    id_token      TEXT NOT NULL,
    refresh_token TEXT,
    verificada    TIMESTAMPTZ NOT NULL,
    creada        TIMESTAMPTZ NOT NULL DEFAULT now()
);
"""


@dataclass(frozen=True)
class App:
    nombre: str          # trazabilidad | tienda
    client_id: str
    secreto: str
    redirects: tuple[str, ...]   # callbacks exactos registrados en el IdP, uno por entrada
    salidas: tuple[str, ...]     # a dónde regresa tras cerrar sesión, una por entrada


def _lista(valor: str) -> tuple[str, ...]:
    return tuple(u.strip() for u in valor.split(",") if u.strip())


def _app(nombre: str) -> App:
    pre = f"OIDC_{nombre.upper()}_"
    return App(nombre, os.environ[pre + "ID"], os.environ[pre + "SECRETO"],
               _lista(os.environ[pre + "REDIRECT"]), _lista(os.environ[pre + "SALIDA"]))


def _del_origen(urls: tuple[str, ...], request: Request) -> str:
    """La URL de la lista con el mismo esquema y host que la petición; si ninguna, la primera.

    Solo se elige entre las URL configuradas (las mismas que acepta el IdP): un Host falso no puede
    mandar el código de autorización a otro sitio. El esquema llega bien detrás de Caddy porque
    uvicorn confía en su X-Forwarded-Proto (Dockerfile)."""
    origen = (request.url.scheme, request.url.netloc.lower())
    for u in urls:
        p = urlsplit(u)
        if (p.scheme, p.netloc.lower()) == origen:
            return u
    return urls[0]


oauth = OAuth()
APPS: dict[str, App] = {}
_tls: ssl.SSLContext | None = None

if HABILITADO:
    # Se valida el certificado del IdP con su propia CA; nunca se desactiva la verificación.
    _tls = ssl.create_default_context(cafile=os.environ["OIDC_CA"])
    for _nombre in ("trazabilidad", "tienda"):
        a = _app(_nombre)
        APPS[_nombre] = a
        oauth.register(
            name=_nombre,
            client_id=a.client_id,
            client_secret=a.secreto,
            server_metadata_url=f"{EMISOR}/.well-known/openid-configuration",
            client_kwargs={"scope": "openid profile email", "code_challenge_method": "S256", "verify": _tls},
        )

router = APIRouter()

# main.py entrega aquí su función de conexión (pool de PostgreSQL)
_conectar: Callable | None = None


def configurar(conectar: Callable) -> None:
    global _conectar
    _conectar = conectar


def preparar_tabla(conexion) -> None:
    conexion.execute(ESQUEMA_SESIONES)


# --- tabla de sesiones (funciones síncronas; se llaman desde un hilo) -----------------------------

def _crear(app: str, usuario: dict, id_token: str, refresh_token: str | None) -> str:
    sid = secrets.token_urlsafe(32)
    with _conectar() as c:
        c.execute("DELETE FROM sesiones WHERE creada < now() - %s", (SESION_DURACION,))
        c.execute(
            "INSERT INTO sesiones (id, app, usuario, id_token, refresh_token, verificada) "
            "VALUES (%s, %s, %s, %s, %s, now())",
            (sid, app, Jsonb(usuario), id_token, refresh_token),
        )
    return sid


def _leer(sid: str) -> dict | None:
    with _conectar() as c:
        return c.execute(
            "SELECT id, app, usuario, id_token, refresh_token, verificada FROM sesiones "
            "WHERE id = %s AND creada > now() - %s",
            (sid, SESION_DURACION),
        ).fetchone()


def _renovada(sid: str, usuario: dict, id_token: str | None, refresh_token: str | None) -> None:
    # El refresh puede traer id_token y refresh_token nuevos; si no los trae, se conservan los
    # anteriores. Guardar el id_token nuevo evita mandar uno vencido como id_token_hint al salir.
    with _conectar() as c:
        c.execute(
            "UPDATE sesiones SET usuario = %s, id_token = COALESCE(%s, id_token), "
            "refresh_token = COALESCE(%s, refresh_token), verificada = now() WHERE id = %s",
            (Jsonb(usuario), id_token or None, refresh_token, sid),
        )


def _borrar(sid: str) -> None:
    with _conectar() as c:
        c.execute("DELETE FROM sesiones WHERE id = %s", (sid,))


# --- utilidades ------------------------------------------------------------------------------------

def destino_seguro(siguiente: str, por_omision: str) -> str:
    """Solo rutas locales (evita redirecciones abiertas a otros sitios)."""
    if siguiente.startswith("/") and not siguiente.startswith("//") and "\\" not in siguiente:
        return siguiente
    return por_omision


def es_interno(u: dict | None) -> bool:
    grupos = set((u or {}).get("grupos", []))
    return bool(grupos & GRUPOS_INTERNOS) or any(g.startswith(PREFIJO_PLANTA) for g in grupos)


def _usuario_de(datos: dict, app: str) -> dict:
    return {
        "uid": datos.get("preferred_username", ""),
        "nombre": datos.get("name") or datos.get("preferred_username", ""),
        "correo": datos.get("email", ""),
        "grupos": sorted(datos.get("groups", [])),
        "app": app,
    }


def _a_login(request: Request, app: str) -> RedirectResponse:
    sig = request.url.path + (f"?{request.url.query}" if request.url.query else "")
    return RedirectResponse(f"/auth/entrar?{urlencode({'app': app, 'siguiente': sig})}", status_code=302)


async def _revalidar(fila: dict) -> dict | None:
    """Renueva el token con el IdP. Devuelve el usuario actualizado, o None si el IdP lo rechaza."""
    a = APPS[fila["app"]]
    if not fila["refresh_token"]:
        return None
    meta = await oauth.create_client(a.nombre).load_server_metadata()
    async with httpx.AsyncClient(verify=_tls, timeout=10) as http:
        r = await http.post(
            meta["token_endpoint"],
            data={"grant_type": "refresh_token", "refresh_token": fila["refresh_token"]},
            auth=(a.client_id, a.secreto),
        )
        if r.status_code != 200:
            return None                       # cuenta deshabilitada, sesión cerrada o vencida
        token = r.json()
        # Grupos al día (alguien pudo cambiar de grupo en el directorio)
        u = await http.get(meta["userinfo_endpoint"],
                           headers={"Authorization": f"Bearer {token['access_token']}"})
        if u.status_code != 200:
            return None
    usuario = _usuario_de(u.json(), a.nombre)
    await run_in_threadpool(_renovada, fila["id"], usuario, token.get("id_token"),
                            token.get("refresh_token"))
    return usuario


async def usuario(request: Request) -> dict | None:
    """Usuario de la sesión, revalidado con el IdP si ya pasaron SESION_REVALIDAR_S segundos."""
    sid = request.session.get("sid")
    if not sid or not HABILITADO:
        return None
    fila = await run_in_threadpool(_leer, sid)
    if fila is None:
        request.session.pop("sid", None)
        request.session.pop("nombre", None)
        return None
    edad = (datetime.now(timezone.utc) - fila["verificada"]).total_seconds()
    if edad < SESION_REVALIDAR_S:
        return fila["usuario"]
    try:
        u = await _revalidar(fila)
    except httpx.HTTPError:
        u = None                               # sin respuesta del IdP: no se extiende la sesión
    if u is None:
        await run_in_threadpool(_borrar, sid)
        request.session.pop("sid", None)
        request.session.pop("nombre", None)
    return u


async def exigir_sesion(request: Request, app: str) -> dict | RedirectResponse:
    """El usuario de esta aplicación, o la redirección a su inicio de sesión."""
    if not HABILITADO:
        raise HTTPException(status_code=503, detail="Inicio de sesión no configurado")
    u = await usuario(request)
    if u is None or u.get("app") != app:
        # Sin sesión, o con una sesión de la otra aplicación: se pide el token de este cliente.
        return _a_login(request, app)
    return u


# --- rutas -----------------------------------------------------------------------------------------

@router.get("/auth/entrar")
async def entrar(request: Request, app: str = "trazabilidad", siguiente: str = ""):
    if not HABILITADO:
        raise HTTPException(status_code=503, detail="Inicio de sesión no configurado")
    if app not in APPS:
        raise HTTPException(status_code=400, detail="Aplicación desconocida")
    request.session[f"siguiente_{app}"] = destino_seguro(siguiente, f"/{app}")
    return await oauth.create_client(app).authorize_redirect(request, _del_origen(APPS[app].redirects, request))


def _app_del_state(request: Request) -> str | None:
    """La app sale del `state` que Authlib guardó al iniciar (permite dos pestañas a la vez)."""
    state = request.query_params.get("state", "")
    for nombre in APPS:
        if f"_state_{nombre}_{state}" in request.session:
            return nombre
    return None


@router.get("/auth/callback")
async def callback(request: Request):
    app = _app_del_state(request)
    if app is None:
        raise HTTPException(status_code=400, detail="Inicio de sesión sin solicitud previa")
    try:
        # Authlib comprueba state, PKCE, nonce, firma y emisor del id_token.
        token = await oauth.create_client(app).authorize_access_token(request)
    except OAuthError as e:
        raise HTTPException(status_code=401, detail=f"No se pudo iniciar sesión: {e.error}") from e
    anterior = request.session.pop("sid", None)
    if anterior:
        await run_in_threadpool(_borrar, anterior)
    nuevo = _usuario_de(token.get("userinfo") or {}, app)
    sid = await run_in_threadpool(_crear, app, nuevo, token.get("id_token", ""), token.get("refresh_token"))
    request.session["sid"] = sid
    request.session["nombre"] = nuevo["nombre"]     # solo para mostrarlo; no autoriza nada
    return RedirectResponse(request.session.pop(f"siguiente_{app}", f"/{app}"), status_code=302)


@router.post("/auth/salir")
async def salir(request: Request):
    """POST (botón), no GET: un enlace o <img> de otro sitio no puede cerrar la sesión."""
    sid = request.session.get("sid")
    fila = await run_in_threadpool(_leer, sid) if (sid and HABILITADO) else None
    request.session.clear()
    if fila is None:
        return RedirectResponse("/", status_code=303)
    await run_in_threadpool(_borrar, sid)
    a = APPS[fila["app"]]
    fin = (await oauth.create_client(a.nombre).load_server_metadata()).get("end_session_endpoint")
    if not fin:
        return RedirectResponse("/", status_code=303)
    params = {"client_id": a.client_id, "post_logout_redirect_uri": _del_origen(a.salidas, request), "id_token_hint": fila["id_token"]}
    return RedirectResponse(f"{fin}?{urlencode(params)}", status_code=303)
