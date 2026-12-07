#!/usr/bin/env python3
"""Ayudante del robot de facturas (Ana) para hablar con el CRM Novamotos.

Usa el permiso de un solo trabajo (JOB) que el CRM manda al llamar al robot; dura 6 horas.
  python auto/crm.py JOB pend                 -> tickets por facturar
  python auto/crm.py JOB foto ID salida.jpg   -> baja la foto del ticket
  python auto/crm.py JOB set ID '{"estado":"procesando"}'
  python auto/crm.py JOB correo ID            -> trae XML/PDF del Gmail de Fer y los liga al ticket
"""
import base64
import json
import sys
import time
import urllib.request

EX = "https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec"


def api(job, op, **p):
    body = json.dumps({"crm": 1, "req": dict(p, op=op, job=job)}, separators=(",", ":")).encode()
    for intento in range(3):
        try:
            req = urllib.request.Request(EX, data=body, headers={"Content-Type": "text/plain"})
            with urllib.request.urlopen(req, timeout=120) as r:
                return json.loads(r.read().decode())
        except Exception as e:  # noqa: BLE001
            if intento == 2:
                return {"err": "red", "detalle": str(e)[:200]}
            time.sleep(3 * (intento + 1))


def main(a):
    if len(a) < 2:
        print(__doc__)
        return 2
    job, cmd = a[0], a[1]
    if cmd == "pend":
        out = api(job, "tfac_pend")
        for t in out.get("t", []) or []:
            t.pop("foto_url", None)
    elif cmd == "foto":
        out = api(job, "tfac_cfdi", id=a[2], tipo="foto")
        if out.get("ok"):
            with open(a[3], "wb") as f:
                f.write(base64.b64decode(out["b"]))
            out = {"ok": True, "archivo": a[3]}
    elif cmd == "set":
        datos = json.loads(a[3]) if len(a) > 3 else {}
        out = api(job, "tfac_set", id=a[2], **datos)
    elif cmd == "correo":
        out = api(job, "tfac_correo", id=a[2] if len(a) > 2 else "")
    else:
        print(__doc__)
        return 2
    print(json.dumps(out, ensure_ascii=False))
    return 0 if out.get("ok") else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
