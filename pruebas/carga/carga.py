#!/usr/bin/env python3
"""Generador de carga de RAÍZ (U2, issue #28).

Solo usa la biblioteca estándar de Python para correr en hq-xal-ctl01 (o en la máquina de un
operador) sin instalar nada. Mide cuántos usuarios simultáneos aguanta un servicio subiendo la
carga por escalones; cada usuario virtual repite la operación sin pausa (peor caso).

Subcomandos:
  http      carga HTTP (portal): GET a una o más URL, cada usuario con su conexión keep-alive
  ldap      carga LDAP (AD): búsqueda anónima del rootDSE, cada usuario con su conexión
  ldap-uno  una sola búsqueda del rootDSE; imprime defaultNamingContext (verificación funcional)
  fio       convierte las salidas JSON de fio (una por escalón) al formato común
  informe   guarda una corrida en docs/pruebas-carga/ y regenera el resumen del servicio

Formato común de una corrida (JSON):
  {servicio, objetivo, operacion, origen, entorno, fecha, umbral_p95_ms, max_errores_pct,
   pausa_humana_s, escalones: [{usuarios, duracion_s, operaciones, errores, por_seg,
   p50_ms, p95_ms, p99_ms}]}
"""
import argparse
import datetime
import http.client
import json
import math
import os
import pathlib
import socket
import sys
import threading
import time
import urllib.parse

AGENTE = "raiz-carga/1 (U2)"


# ---------------------------------------------------------------- estadística
def percentil(ordenados, p):
    if not ordenados:
        return None
    k = max(0, math.ceil(p / 100 * len(ordenados)) - 1)
    return ordenados[k]


def redondear(x, nd=1):
    return None if x is None else round(x, nd)


# ---------------------------------------------------------------- clientes
class ClienteHttp:
    """Un usuario virtual: conexión keep-alive propia; recorre las URL en orden."""

    def __init__(self, urls, esperado, timeout, desfase):
        self.urls = [urllib.parse.urlsplit(u) for u in urls]
        self.esperado = esperado.encode() if esperado else None
        self.timeout = timeout
        self.i = desfase
        self.conn = None

    def operar(self):
        u = self.urls[self.i % len(self.urls)]
        self.i += 1
        if self.conn is None:
            clase = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
            self.conn = clase(u.hostname, u.port, timeout=self.timeout)
        ruta = (u.path or "/") + (("?" + u.query) if u.query else "")
        try:
            self.conn.request("GET", ruta, headers={"User-Agent": AGENTE})
            r = self.conn.getresponse()
            cuerpo = r.read()
        except Exception:
            self.cerrar()
            raise
        if r.will_close:
            self.cerrar()
        return r.status == 200 and (self.esperado is None or self.esperado in cuerpo)

    def cerrar(self):
        if self.conn is not None:
            self.conn.close()
            self.conn = None


def _tlv(etiqueta, contenido):
    n = len(contenido)
    if n < 0x80:
        largo = bytes([n])
    else:
        b = n.to_bytes((n.bit_length() + 7) // 8, "big")
        largo = bytes([0x80 | len(b)]) + b
    return bytes([etiqueta]) + largo + contenido


def _entero(etiqueta, n):
    return _tlv(etiqueta, n.to_bytes(max(1, (n.bit_length() + 8) // 8), "big", signed=True))


def peticion_rootdse(id_mensaje, atributo):
    """SearchRequest LDAPv3 anónimo: base "", scope base, filtro (objectClass=*)."""
    busqueda = (
        _tlv(0x04, b"")                 # baseObject ""
        + _entero(0x0A, 0)              # scope baseObject
        + _entero(0x0A, 0)              # derefAliases never
        + _entero(0x02, 0)              # sizeLimit
        + _entero(0x02, 10)             # timeLimit (s)
        + _tlv(0x01, b"\x00")           # typesOnly FALSE
        + _tlv(0x87, b"objectClass")    # filtro present
        + _tlv(0x30, _tlv(0x04, atributo.encode()))
    )
    return _tlv(0x30, _entero(0x02, id_mensaje) + _tlv(0x63, busqueda))


def _leer_exacto(sock, n):
    datos = b""
    while len(datos) < n:
        trozo = sock.recv(n - len(datos))
        if not trozo:
            raise ConnectionError("el servidor cerró la conexión")
        datos += trozo
    return datos


def _leer_mensaje(sock):
    cab = _leer_exacto(sock, 2)
    largo = cab[1]
    if largo & 0x80:
        largo = int.from_bytes(_leer_exacto(sock, largo & 0x7F), "big")
    return _leer_exacto(sock, largo)


def _operacion(mensaje):
    """Devuelve (etiqueta de la operación, contenido) de un LDAPMessage ya sin su SEQUENCE."""
    pos = 2 + mensaje[1]                # salta messageID (INTEGER corto)
    etiqueta = mensaje[pos]
    largo = mensaje[pos + 1]
    pos += 2
    if largo & 0x80:
        k = largo & 0x7F
        largo = int.from_bytes(mensaje[pos:pos + k], "big")
        pos += k
    return etiqueta, mensaje[pos:pos + largo]


def _tlvs(datos):
    """Recorre los TLV BER de `datos` y devuelve [(etiqueta, contenido)]."""
    pos, salida = 0, []
    while pos < len(datos):
        etiqueta, largo = datos[pos], datos[pos + 1]
        pos += 2
        if largo & 0x80:
            k = largo & 0x7F
            largo = int.from_bytes(datos[pos:pos + k], "big")
            pos += k
        salida.append((etiqueta, datos[pos:pos + largo]))
        pos += largo
    return salida


def valor_atributo(entrada):
    """Primer valor del primer atributo de un SearchResultEntry (objectName, attributes)."""
    partes = _tlvs(entrada)
    if len(partes) < 2:
        return ""
    for _, atributo in _tlvs(partes[1][1]):         # PartialAttribute ::= SEQUENCE {type, vals}
        tipo_y_valores = _tlvs(atributo)
        valores = _tlvs(tipo_y_valores[1][1]) if len(tipo_y_valores) > 1 else []
        if valores:
            return valores[0][1].decode(errors="replace")
    return ""


class ClienteLdap:
    """Un usuario virtual LDAP: conexión TCP propia; cada operación es una búsqueda del rootDSE."""

    def __init__(self, servidor, puerto, atributo, esperado, timeout):
        self.dir = (servidor, puerto)
        self.atributo = atributo
        self.esperado = esperado.encode() if esperado else None
        self.timeout = timeout
        self.sock = None
        self.id = 0

    def buscar(self):
        if self.sock is None:
            self.sock = socket.create_connection(self.dir, timeout=self.timeout)
        self.id = self.id % 0x7FFF + 1
        try:
            self.sock.sendall(peticion_rootdse(self.id, self.atributo))
            entradas = b""
            while True:
                etiqueta, contenido = _operacion(_leer_mensaje(self.sock))
                if etiqueta == 0x64:            # SearchResultEntry
                    entradas += contenido
                elif etiqueta == 0x65:          # SearchResultDone: ENUMERATED resultCode
                    return contenido[2], entradas
        except Exception:
            self.cerrar()
            raise

    def operar(self):
        codigo, entradas = self.buscar()
        return codigo == 0 and (self.esperado is None or self.esperado in entradas)

    def cerrar(self):
        if self.sock is not None:
            self.sock.close()
            self.sock = None


# ---------------------------------------------------------------- motor de escalones
def correr_escalon(fabrica, usuarios, duracion):
    latencias, errores, candado = [], [0], threading.Lock()
    salida = threading.Barrier(usuarios + 1)
    fin = [0.0]

    def usuario(i):
        cliente = fabrica(i)
        mias, mal = [], 0
        salida.wait()
        while time.monotonic() < fin[0]:
            t0 = time.perf_counter()
            try:
                ok = cliente.operar()
            except Exception:
                ok = False
            dt = (time.perf_counter() - t0) * 1000
            if ok:
                mias.append(dt)
            else:
                mal += 1
                time.sleep(0.05)        # no martillar un servicio que ya está fallando
        cliente.cerrar()
        with candado:
            latencias.extend(mias)
            errores[0] += mal

    hilos = [threading.Thread(target=usuario, args=(i,), daemon=True) for i in range(usuarios)]
    for h in hilos:
        h.start()
    fin[0] = time.monotonic() + duracion
    inicio = time.monotonic()
    cpu0 = os.times()
    salida.wait()
    for h in hilos:
        h.join(duracion + 60)
    real = time.monotonic() - inicio
    cpu1 = os.times()
    # Núcleos que usó el propio generador: si se acerca a 1, el límite puede ser el generador (GIL)
    cpu_generador = ((cpu1.user - cpu0.user) + (cpu1.system - cpu0.system)) / real
    latencias.sort()
    total = len(latencias) + errores[0]
    return {
        "usuarios": usuarios,
        "duracion_s": round(real, 1),
        "operaciones": total,
        "errores": errores[0],
        "por_seg": round(len(latencias) / real, 1),
        "p50_ms": redondear(percentil(latencias, 50)),
        "p95_ms": redondear(percentil(latencias, 95)),
        "p99_ms": redondear(percentil(latencias, 99)),
        "cpu_generador": round(cpu_generador, 2),
    }


def pct_errores(e):
    return 100.0 * e["errores"] / e["operaciones"] if e["operaciones"] else 100.0


def correr(args, fabrica, operacion):
    escalones = []
    for n in [int(x) for x in args.escalones.split(",")]:
        e = correr_escalon(fabrica, n, args.duracion)
        escalones.append(e)
        print(f"  {n:>4} usuarios: {e['por_seg']:>8} op/s  p95 {e['p95_ms']} ms  "
              f"errores {e['errores']}/{e['operaciones']}", file=sys.stderr, flush=True)
        # Corte de seguridad: no seguir subiendo si el servicio ya está muy mal
        if pct_errores(e) > args.corte_errores_pct:
            print(f"  corte: más de {args.corte_errores_pct} % de errores", file=sys.stderr)
            break
        if e["p95_ms"] is not None and e["p95_ms"] > args.umbral_p95_ms * args.corte_factor_p95:
            print(f"  corte: p95 por encima de {args.corte_factor_p95}x el umbral", file=sys.stderr)
            break
        time.sleep(args.pausa)
    corrida = {
        "servicio": args.servicio,
        "objetivo": args.objetivo,
        "operacion": operacion,
        "origen": args.origen or socket.gethostname(),
        "entorno": args.entorno,
        "fecha": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "umbral_p95_ms": args.umbral_p95_ms,
        "max_errores_pct": args.max_errores_pct,
        "pausa_humana_s": args.pausa_humana,
        "escalones": escalones,
    }
    escribir_json(args.salida, corrida)


def escribir_json(ruta, datos):
    texto = json.dumps(datos, ensure_ascii=False, indent=2) + "\n"
    if ruta and ruta != "-":
        pathlib.Path(ruta).write_text(texto, encoding="utf-8")
    else:
        sys.stdout.write(texto)


# ---------------------------------------------------------------- fio (NAS)
def desde_fio(args):
    escalones = []
    for ruta in args.archivos:
        datos = json.loads(pathlib.Path(ruta).read_text(encoding="utf-8"))
        job = datos["jobs"][0]                      # --group_reporting: un solo job agregado
        usuarios = int(datos.get("global options", {}).get("numjobs")
                       or job["job options"].get("numjobs", 1))
        ops, por_seg, p50, p95, p99 = 0, 0.0, [], [], []
        for lado in ("read", "write"):
            d = job[lado]
            if not d.get("total_ios"):
                continue
            ops += d["total_ios"]
            por_seg += d["iops"]
            pc = d["clat_ns"].get("percentile", {})
            p50.append(pc.get("50.000000", 0) / 1e6)
            p95.append(pc.get("95.000000", 0) / 1e6)
            p99.append(pc.get("99.000000", 0) / 1e6)
        escalones.append({
            "usuarios": usuarios,
            "duracion_s": float(job["job options"].get("runtime", 0)),
            "operaciones": ops,
            "errores": ops if job.get("error") else 0,
            "por_seg": round(por_seg, 1),
            "p50_ms": redondear(max(p50) if p50 else None),
            "p95_ms": redondear(max(p95) if p95 else None),
            "p99_ms": redondear(max(p99) if p99 else None),
        })
    escalones.sort(key=lambda e: e["usuarios"])
    corrida = {
        "servicio": args.servicio,
        "objetivo": args.objetivo,
        "operacion": args.operacion,
        "origen": args.origen,
        "entorno": args.entorno,
        "fecha": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "umbral_p95_ms": args.umbral_p95_ms,
        "max_errores_pct": args.max_errores_pct,
        "pausa_humana_s": args.pausa_humana,
        "escalones": escalones,
    }
    escribir_json(args.salida, corrida)


# ---------------------------------------------------------------- informe
def capacidad(c):
    """Mayor escalón (consecutivo desde el primero) con p95 y errores dentro del umbral."""
    cap, ultimo_ok = 0, None
    for e in c["escalones"]:
        ok = (pct_errores(e) <= c["max_errores_pct"]
              and e["p95_ms"] is not None and e["p95_ms"] <= c["umbral_p95_ms"])
        if not ok:
            return cap, ultimo_ok, True
        cap, ultimo_ok = e["usuarios"], e
    return cap, ultimo_ok, False


def resumen(c):
    cap, e, limite = capacidad(c)
    r = {"capacidad": cap, "limite_alcanzado": limite,
         "por_seg": e["por_seg"] if e else 0, "p95_ms": e["p95_ms"] if e else None,
         "max_por_seg": max((x["por_seg"] for x in c["escalones"]), default=0)}
    # Ley de Little: usuarios reales = rendimiento × (pausa entre clics + respuesta)
    if c.get("pausa_humana_s") and e:
        r["usuarios_reales"] = int(e["por_seg"] * (c["pausa_humana_s"] + e["p95_ms"] / 1000))
    return r


def mismo_orden(a, b):
    if a <= 0 or b <= 0:
        return a == b
    return abs(math.log10(a / b)) < 1


def texto_capacidad(r):
    return f"{r['capacidad']}" if r["limite_alcanzado"] else f"≥ {r['capacidad']} (sin llegar al límite)"


def informe(args):
    corrida = json.loads(pathlib.Path(args.corrida).read_text(encoding="utf-8"))
    if args.recursos:
        corrida["cpu_max_nucleos"] = json.loads(args.recursos)
    base = pathlib.Path(args.directorio)
    dir_res = base / "resultados"
    dir_res.mkdir(parents=True, exist_ok=True)
    marca = corrida["fecha"][:19].replace(":", "").replace("-", "")
    destino = dir_res / f"{corrida['servicio']}-{marca}.json"
    escribir_json(str(destino), corrida)

    corridas = []
    for f in sorted(dir_res.glob(f"{corrida['servicio']}-*.json")):
        corridas.append(json.loads(f.read_text(encoding="utf-8")))
    corridas.sort(key=lambda c: c["fecha"])

    s = corrida["servicio"]
    lineas = [
        f"# Pruebas de carga: {s}",
        "",
        "Generado por `pruebas/carga-" + s + ".yml` (no editar a mano). Método y umbrales en",
        "[README.md](README.md) y en el [ADR 0009](../adr/0009-pruebas-de-carga.md).",
        "",
        f"- **Objetivo**: {corrida['objetivo']}",
        f"- **Operación**: {corrida['operacion']}",
        f"- **Criterio**: p95 ≤ {corrida['umbral_p95_ms']} ms y errores ≤ {corrida['max_errores_pct']} %",
        "",
        "## Corridas",
        "",
        "| Fecha | Origen | Entorno | Usuarios simultáneos que aguanta | op/s en ese punto | p95 (ms) | op/s máximo |"
        + (" Usuarios reales estimados |" if corrida.get("pausa_humana_s") else ""),
        "|---|---|---|---|---|---|---|" + ("---|" if corrida.get("pausa_humana_s") else ""),
    ]
    for c in corridas:
        r = resumen(c)
        fila = (f"| {c['fecha'][:16].replace('T', ' ')} | {c['origen']} | {c['entorno']} | "
                f"{texto_capacidad(r)} | {r['por_seg']} | {r['p95_ms']} | {r['max_por_seg']} |")
        if corrida.get("pausa_humana_s"):
            fila += f" {r.get('usuarios_reales', '—')} |"
        lineas.append(fila)

    if len(corridas) >= 2:
        a, b = resumen(corridas[-2]), resumen(corridas[-1])
        cap_ok = mismo_orden(a["capacidad"], b["capacidad"])
        rps_ok = mismo_orden(a["max_por_seg"], b["max_por_seg"])
        veredicto = "**reproducible**" if cap_ok and rps_ok else "**NO reproducible**"
        lineas += [
            "",
            "## Reproducibilidad (últimas dos corridas)",
            "",
            f"- Usuarios que aguanta: {a['capacidad']} y {b['capacidad']} → "
            + ("mismo orden de magnitud" if cap_ok else "distinto orden de magnitud"),
            f"- op/s máximo: {a['max_por_seg']} y {b['max_por_seg']} → "
            + ("mismo orden de magnitud" if rps_ok else "distinto orden de magnitud"),
            f"- Veredicto: {veredicto} (criterio del issue #28: el mismo orden de magnitud).",
        ]

    ultima = corridas[-1]
    con_cpu = any("cpu_generador" in e for e in ultima["escalones"])
    lineas += [
        "",
        f"## Detalle de la última corrida ({ultima['fecha'][:16].replace('T', ' ')})",
        "",
        "Las latencias son solo de las operaciones exitosas; los errores se cuentan aparte.",
        "",
        "| Usuarios | Duración (s) | Operaciones | Errores | op/s | p50 (ms) | p95 (ms) | p99 (ms) |"
        + (" CPU del generador (núcleos) |" if con_cpu else ""),
        "|---|---|---|---|---|---|---|---|" + ("---|" if con_cpu else ""),
    ]
    for e in ultima["escalones"]:
        lineas.append(f"| {e['usuarios']} | {e['duracion_s']} | {e['operaciones']} | {e['errores']} | "
                      f"{e['por_seg']} | {e['p50_ms']} | {e['p95_ms']} | {e['p99_ms']} |"
                      + (f" {e.get('cpu_generador', '—')} |" if con_cpu else ""))
    if ultima.get("cpu_max_nucleos"):
        lineas += ["", "CPU máxima ocupada durante la corrida (núcleos en uso / núcleos, según el monitoreo U1): "
                   + ", ".join(f"{h} {v[0]}/{v[1]}" for h, v in sorted(ultima["cpu_max_nucleos"].items()))]
    (base / f"{s}.md").write_text("\n".join(lineas) + "\n", encoding="utf-8")

    r = resumen(corrida)
    print(json.dumps({"archivo": str(destino), **r}, ensure_ascii=False))


# ---------------------------------------------------------------- línea de órdenes
def comunes(p):
    p.add_argument("--servicio", required=True)
    p.add_argument("--objetivo", required=True, help="descripción del objetivo (aparece en el informe)")
    p.add_argument("--origen", default="", help="desde dónde se generó la carga")
    p.add_argument("--entorno", default="")
    p.add_argument("--umbral-p95-ms", type=float, required=True)
    p.add_argument("--max-errores-pct", type=float, default=1.0)
    p.add_argument("--pausa-humana", type=float, default=0, help="s entre clics de un usuario real (0 = no estimar)")
    p.add_argument("--salida", default="-")


def de_carga(p):
    comunes(p)
    p.add_argument("--escalones", default="1,5,10,25,50")
    p.add_argument("--duracion", type=float, default=20, help="s por escalón")
    p.add_argument("--pausa", type=float, default=5, help="s de descanso entre escalones")
    p.add_argument("--timeout", type=float, default=10)
    p.add_argument("--corte-errores-pct", type=float, default=20)
    p.add_argument("--corte-factor-p95", type=float, default=5)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="orden", required=True)

    p = sub.add_parser("http")
    de_carga(p)
    p.add_argument("--url", action="append", required=True)
    p.add_argument("--esperado", default="", help="texto que debe venir en la respuesta")

    p = sub.add_parser("ldap")
    de_carga(p)
    p.add_argument("--servidor", required=True)
    p.add_argument("--puerto", type=int, default=389)
    p.add_argument("--atributo", default="defaultNamingContext")
    p.add_argument("--esperado", default="")

    p = sub.add_parser("ldap-uno")
    p.add_argument("--servidor", required=True)
    p.add_argument("--puerto", type=int, default=389)
    p.add_argument("--atributo", default="defaultNamingContext")
    p.add_argument("--timeout", type=float, default=10)

    p = sub.add_parser("fio")
    comunes(p)
    p.add_argument("--operacion", required=True)
    p.add_argument("archivos", nargs="+")

    p = sub.add_parser("informe")
    p.add_argument("--corrida", required=True)
    p.add_argument("--directorio", required=True)
    p.add_argument("--recursos", default="", help='JSON {"host": [núcleos en uso, núcleos]} del monitoreo')

    args = ap.parse_args()
    if args.orden == "http":
        correr(args, lambda i: ClienteHttp(args.url, args.esperado, args.timeout, i),
               "GET " + ", ".join(urllib.parse.urlsplit(u).path for u in args.url))
    elif args.orden == "ldap":
        correr(args, lambda i: ClienteLdap(args.servidor, args.puerto, args.atributo, args.esperado, args.timeout),
               f"búsqueda LDAP anónima del rootDSE ({args.atributo})")
    elif args.orden == "ldap-uno":
        c = ClienteLdap(args.servidor, args.puerto, args.atributo, "", args.timeout)
        codigo, entradas = c.buscar()
        c.cerrar()
        print(json.dumps({"codigo": codigo, args.atributo: valor_atributo(entradas)}))
        sys.exit(0 if codigo == 0 else 1)
    elif args.orden == "fio":
        desde_fio(args)
    elif args.orden == "informe":
        informe(args)


if __name__ == "__main__":
    main()
