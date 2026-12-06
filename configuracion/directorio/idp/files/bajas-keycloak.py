#!/usr/bin/env python3
"""Aplica en Keycloak las bajas del LDAP: deshabilita la cuenta y cierra sus sesiones.

Lo corre bajas-keycloak.timer cada pocos minutos y también el rol `idp`. El LDAP es la única fuente
de verdad: ya rechaza el inicio de sesión de una baja (ppolicy); esto corta las sesiones abiertas.

- Solo el centinela de baja (000001010000Z) y las temporales vencidas (pwdEndTime). Los bloqueos
  temporales de la ppolicy (10 intentos, 15 min) también escriben pwdAccountLockedTime y no son bajas.
- Nunca rehabilita a nadie: eso es manual, a propósito (ADR 0006).
- Imprime una línea por cambio; sin cambios no imprime nada (el rol lo usa para `changed`).
"""
import http.client
import json
import re
import socket
import ssl
import subprocess
import sys
import time
import urllib.parse

CONFIG = "/etc/keycloak/bajas.json"
FALLAS = (OSError, RuntimeError, http.client.HTTPException, subprocess.SubprocessError)


def bloqueados(c):
    ahora = time.strftime("%Y%m%d%H%M%SZ", time.gmtime())
    filtro = f"(|(pwdAccountLockedTime=000001010000Z)(pwdEndTime<={ahora}))"
    r = subprocess.run(
        ["ldapsearch", "-ZZ", "-LLL", "-x", "-o", "ldif-wrap=no", "-o", "nettimeout=10", "-H", c["ldap_url"],
         "-D", c["ldap_bind_dn"], "-y", "/dev/stdin", "-b", c["ldap_usuarios_dn"], filtro, "uid"],
        input=c["ldap_password"], env={"PATH": "/usr/bin:/bin", "LDAPTLS_CACERT": c["ldap_ca"]},
        capture_output=True, text=True, timeout=60, check=False)
    if r.returncode != 0:
        raise RuntimeError(f"ldapsearch terminó con {r.returncode}: {r.stderr.strip()}")
    return re.findall(r"^uid: (.+)$", r.stdout, re.M)


class ConexionLocal(http.client.HTTPSConnection):
    """Se conecta a Keycloak en local (no publica /admin en otro lado) y valida su certificado por el
    nombre público: los certificados creados por versiones anteriores del rol no incluyen 127.0.0.1."""

    def __init__(self, direccion, nombre, ca):
        super().__init__(nombre, timeout=20)
        self.direccion, self.tls = direccion, ssl.create_default_context(cafile=ca)

    def connect(self):
        self.sock = self.tls.wrap_socket(
            socket.create_connection(self.direccion, self.timeout), server_hostname=self.host)


class Keycloak:
    def __init__(self, c):
        self.c, self.realm = c, c["realm"]
        self.token = None
        self.token = self.pedir("POST", f"/realms/{self.realm}/protocol/openid-connect/token", formulario={
            "grant_type": "client_credentials", "client_id": c["cliente"], "client_secret": c["cliente_secreto"],
        })["access_token"]

    def pedir(self, metodo, ruta, cuerpo=None, formulario=None):
        cabeceras, datos = {}, None
        if self.token:
            cabeceras["Authorization"] = f"Bearer {self.token}"
        if formulario is not None:
            datos = urllib.parse.urlencode(formulario).encode()
            cabeceras["Content-Type"] = "application/x-www-form-urlencoded"
        elif cuerpo is not None:
            datos, cabeceras["Content-Type"] = json.dumps(cuerpo).encode(), "application/json"
        con = ConexionLocal(("127.0.0.1", self.c["keycloak_puerto"]), self.c["keycloak_nombre"], self.c["keycloak_ca"])
        try:
            con.request(metodo, ruta, body=datos, headers=cabeceras)
            r = con.getresponse()
            texto = r.read()
        finally:
            con.close()
        if r.status >= 300:
            raise RuntimeError(f"Keycloak respondió {r.status} a {metodo} {ruta.split('?')[0]}")
        return json.loads(texto) if texto else None

    def usuarios(self, metodo, ruta, cuerpo=None):
        return self.pedir(metodo, f"/admin/realms/{self.realm}/users{ruta}", cuerpo)


def dar_de_baja(kc, uid):
    for u in kc.usuarios("GET", "?" + urllib.parse.urlencode({"username": uid, "exact": "true"})):
        if u["enabled"]:
            kc.usuarios("PUT", f"/{u['id']}", {"enabled": False})
            print(f"{uid}: cuenta deshabilitada", flush=True)
        # Aparte de `enabled`: si una corrida anterior se cortó aquí, la siguiente cierra la sesión
        if kc.usuarios("GET", f"/{u['id']}/sessions"):
            kc.usuarios("POST", f"/{u['id']}/logout")
            print(f"{uid}: sesiones cerradas", flush=True)


def main():
    with open(CONFIG, encoding="utf-8") as f:
        c = json.load(f)
    errores = []
    try:
        # Se comprueba el acceso a Keycloak aunque no haya bajas: si algo está roto, que falle hoy (en
        # el rol o en el temporizador) y no el día de la primera baja.
        kc = Keycloak(c)
        kc.usuarios("GET", "?max=1")
        for uid in bloqueados(c):
            try:
                dar_de_baja(kc, uid)
            except FALLAS as e:          # una cuenta con problemas no detiene a las demás
                errores.append(f"{uid}: {e}")
    except FALLAS as e:
        errores.append(str(e))
    if errores:
        sys.exit("No se pudieron aplicar las bajas: " + "; ".join(errores))


if __name__ == "__main__":
    main()
