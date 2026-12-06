"""Inicio de sesión con OIDC contra el IdP de la ficha (Keycloak, realm `litoralcafe`, #24).

Un cliente OIDC por aplicación (ficha 6.5): el portal de trazabilidad usa `portal-trazabilidad` y la
tienda usa `tienda`, aunque las sirva la misma app. Flujo Authorization Code con PKCE S256 y secreto
del cliente (docs/contratos/oidc.md).

Configuración (variables de entorno, las escribe el rol `portal`):
- OIDC_EMISOR                       https://sso.litoralcafe.mx/realms/litoralcafe
- OIDC_CA                           certificado del IdP (autofirmado) para validar TLS
- OIDC_<APP>_ID / _SECRETO / _REDIRECT / _SALIDA   por aplicación (TRAZABILIDAD, TIENDA)
- SESION_SECRETO, SESION_SEGURA     firma de la cookie de sesión y si exige HTTPS

Sin OIDC_EMISOR el portal funciona igual que antes, solo sin inicio de sesión.
"""
import os
import ssl
from dataclasses import dataclass
from urllib.parse import urlencode

from authlib.integrations.starlette_client import OAuth, OAuthError
from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import RedirectResponse

EMISOR = os.environ.get("OIDC_EMISOR", "")
HABILITADO = bool(EMISOR)

# Grupos del directorio (ficha 6.5) que pueden ver la vista interna de trazabilidad
GRUPOS_INTERNOS = {"ti", "calidad-exportacion"}
PREFIJO_PLANTA = "planta-"


@dataclass(frozen=True)
class App:
    nombre: str          # trazabilidad | tienda
    client_id: str
    secreto: str
    redirect: str        # callback exacto registrado en el IdP
    salida: str          # a dónde regresa tras cerrar sesión


def _app(nombre: str) -> App:
    pre = f"OIDC_{nombre.upper()}_"
    return App(nombre, os.environ[pre + "ID"], os.environ[pre + "SECRETO"],
               os.environ[pre + "REDIRECT"], os.environ[pre + "SALIDA"])


oauth = OAuth()
APPS: dict[str, App] = {}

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


def destino_seguro(siguiente: str, por_omision: str) -> str:
    """Solo rutas locales (evita redirecciones abiertas a otros sitios)."""
    if siguiente.startswith("/") and not siguiente.startswith("//") and "\\" not in siguiente:
        return siguiente
    return por_omision


def usuario(request: Request) -> dict | None:
    return request.session.get("usuario")


def es_interno(u: dict | None) -> bool:
    grupos = set((u or {}).get("grupos", []))
    return bool(grupos & GRUPOS_INTERNOS) or any(g.startswith(PREFIJO_PLANTA) for g in grupos)


def exigir_sesion(request: Request, app: str) -> dict | RedirectResponse:
    """Devuelve el usuario, o la redirección al inicio de sesión de esa aplicación."""
    u = usuario(request)
    if u is None:
        if not HABILITADO:
            raise HTTPException(status_code=503, detail="Inicio de sesión no configurado")
        sig = request.url.path + (f"?{request.url.query}" if request.url.query else "")
        return RedirectResponse(f"/auth/entrar?{urlencode({'app': app, 'siguiente': sig})}", status_code=302)
    return u


@router.get("/auth/entrar")
async def entrar(request: Request, app: str = "trazabilidad", siguiente: str = ""):
    if not HABILITADO:
        raise HTTPException(status_code=503, detail="Inicio de sesión no configurado")
    if app not in APPS:
        raise HTTPException(status_code=400, detail="Aplicación desconocida")
    request.session["oidc_app"] = app
    request.session["siguiente"] = destino_seguro(siguiente, f"/{app}")
    cliente = oauth.create_client(app)
    return await cliente.authorize_redirect(request, APPS[app].redirect)


@router.get("/auth/callback")
async def callback(request: Request):
    app = request.session.pop("oidc_app", None)
    if app not in APPS:
        raise HTTPException(status_code=400, detail="Inicio de sesión sin solicitud previa")
    try:
        # Authlib comprueba state, PKCE, nonce, firma y emisor del id_token.
        token = await oauth.create_client(app).authorize_access_token(request)
    except OAuthError as e:
        raise HTTPException(status_code=401, detail=f"No se pudo iniciar sesión: {e.error}") from e
    datos = token.get("userinfo") or {}
    request.session["usuario"] = {
        "uid": datos.get("preferred_username", ""),
        "nombre": datos.get("name") or datos.get("preferred_username", ""),
        "correo": datos.get("email", ""),
        "grupos": sorted(datos.get("groups", [])),
        "app": app,
    }
    # Solo para cerrar la sesión en el IdP (id_token_hint); no se usa para autorizar.
    request.session["id_token"] = token.get("id_token", "")
    return RedirectResponse(request.session.pop("siguiente", f"/{app}"), status_code=302)


@router.get("/auth/salir")
async def salir(request: Request):
    u = usuario(request)
    id_token = request.session.get("id_token", "")
    request.session.clear()
    if not HABILITADO or u is None:
        return RedirectResponse("/", status_code=302)
    a = APPS[u["app"]]
    metadatos = await oauth.create_client(a.nombre).load_server_metadata()
    fin = metadatos.get("end_session_endpoint")
    if not fin:
        return RedirectResponse("/", status_code=302)
    params = {"client_id": a.client_id, "post_logout_redirect_uri": a.salida}
    if id_token:
        params["id_token_hint"] = id_token
    return RedirectResponse(f"{fin}?{urlencode(params)}", status_code=302)
