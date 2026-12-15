#!/usr/bin/env python3
"""Inicio de sesión real de una cuenta en varias apps del portal por el IdP (U5, #77).

Sigue el flujo del navegador: /auth/entrar?app=<app> del portal → formulario de Keycloak →
usuario y contraseña → callback del portal → página de la app. Valida el certificado del IdP con
su CA (la que se copia de hq-xal-idp01). Cada app usa su propia sesión (cookies nuevas), así se
comprueba que la misma cuenta entra con su contraseña a cada servicio.

Uso: sso.py <url_portal> <ca_idp> <usuario> <app> [<app> ...]   (contraseña por la entrada estándar)
Sale con 0 si entró a todas; si no, con 1 y el motivo.
"""
import html
import http.cookiejar
import re
import ssl
import sys
import urllib.parse
import urllib.request


def entrar(portal: str, ca: str, usuario: str, clave: str, app: str) -> str:
    tls = ssl.create_default_context(cafile=ca)
    jar = http.cookiejar.CookieJar()
    web = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar),
                                      urllib.request.HTTPSHandler(context=tls))
    r = web.open(f"{portal}/auth/entrar?app={app}", timeout=20)
    pagina = r.read().decode("utf-8", "replace")
    m = re.search(r'<form[^>]*id="kc-form-login"[^>]*action="([^"]+)"', pagina)
    if not m:
        raise RuntimeError(f"no llegó al formulario del IdP (quedó en {r.geturl()})")
    accion = html.unescape(m.group(1))
    datos = urllib.parse.urlencode({"username": usuario, "password": clave, "credentialId": ""}).encode()
    r = web.open(accion, data=datos, timeout=20)
    final = urllib.parse.urlparse(r.geturl())
    pagina = r.read().decode("utf-8", "replace")
    esperado = urllib.parse.urlparse(portal)
    if "kc-form-login" in pagina or final.netloc != esperado.netloc:
        error = re.search(r'id="input-error"[^>]*>\s*([^<]+)', pagina)
        raise RuntimeError(f"el IdP no la dejó entrar ({error.group(1).strip() if error else r.geturl()})")
    if not final.path.startswith(f"/{app}"):
        raise RuntimeError(f"el portal no abrió /{app} (terminó en {final.path})")
    return final.path


def main() -> int:
    if len(sys.argv) < 5:
        print("Uso: sso.py <url_portal> <ca_idp> <usuario> <app> [<app> ...]")
        return 2
    portal, ca, usuario, apps = sys.argv[1].rstrip("/"), sys.argv[2], sys.argv[3], sys.argv[4:]
    clave = sys.stdin.read().rstrip("\n")
    fallas = 0
    for app in apps:
        try:
            print(f"{usuario} entró a {app}: {entrar(portal, ca, usuario, clave, app)}")
        except Exception as e:  # cualquier falla de red, TLS o de login cuenta como falla
            print(f"{usuario} NO entró a {app}: {e}")
            fallas += 1
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
