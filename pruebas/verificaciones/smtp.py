#!/usr/bin/env python3
"""Sonda SMTP de solo lectura para pruebas/verificaciones/correo.yml (U8, issue #62).

Se conecta, lee el saludo 220, manda EHLO y, con --starttls, comprueba que el servidor anuncia
STARTTLS y que el TLS se negocia. Cierra con QUIT: no manda ningún correo. Solo biblioteca estándar.
Imprime una línea JSON con lo que vio; termina en 1 si algo no se cumple.
"""
import argparse
import json
import smtplib
import socket
import ssl
import sys


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("servidor")
    ap.add_argument("--puerto", type=int, default=25)
    ap.add_argument("--starttls", action="store_true", help="exigir STARTTLS anunciado y negociado")
    ap.add_argument("--timeout", type=float, default=10)
    ap.add_argument("--ehlo", default=socket.getfqdn(), help="nombre con el que se presenta (FQDN del nodo de control)")
    a = ap.parse_args()

    r = {"servidor": a.servidor, "puerto": a.puerto}
    s = None
    try:
        # Con el servidor en el constructor: falla (SMTPConnectError) si el saludo no es 220, y
        # starttls() tiene el nombre del servidor.
        s = smtplib.SMTP(a.servidor, a.puerto, local_hostname=a.ehlo, timeout=a.timeout)
        codigo, respuesta = s.ehlo()
        r["ehlo"] = f"{codigo} {respuesta.decode(errors='replace').splitlines()[0]}"
        if codigo != 250:
            raise RuntimeError(f"EHLO rechazado: {r['ehlo']}")
        r["starttls_anunciado"] = s.has_extn("starttls")
        if a.starttls:
            if not r["starttls_anunciado"]:
                raise RuntimeError("no anuncia STARTTLS")
            # Certificado autofirmado en el laboratorio: aquí solo se comprueba que el TLS se negocia.
            ctx = ssl.create_default_context()
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
            s.starttls(context=ctx)
            r["tls"] = s.sock.version()
        s.quit()
    except Exception as e:  # noqa: BLE001 - cualquier falla es "no funciona"
        r["error"] = f"{type(e).__name__}: {e}"
        print(json.dumps(r, ensure_ascii=False))
        return 1
    finally:
        if s is not None:
            s.close()   # tras quit() no hace nada; si algo falló a medias, cierra el socket
    print(json.dumps(r, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
