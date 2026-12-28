#!/usr/bin/env python3
"""Navegador para el robot de facturas: un Chromium que se queda abierto entre comandos.

  python auto/web.py start                  -> abre el navegador (en segundo plano)
  python auto/web.py goto URL
  python auto/web.py shot [archivo]         -> captura (por defecto /tmp/shot.png); míralo con Read
  python auto/web.py text                   -> texto visible de la página
  python auto/web.py campos                 -> inputs, selects y botones con un selector para cada uno
  python auto/web.py click X Y              -> clic en coordenadas de la captura
  python auto/web.py clic SELECTOR          -> clic en un selector CSS o text=...
  python auto/web.py fill SELECTOR TEXTO    -> escribe en un campo (lo limpia antes)
  python auto/web.py type TEXTO             -> teclea donde esté el cursor
  python auto/web.py key TECLA              -> Enter, Tab, Control+A...
  python auto/web.py select SELECTOR VALOR  -> elige en un <select> (por valor o texto)
  python auto/web.py scroll DY              -> desplaza la página
  python auto/web.py js CODIGO              -> evalúa JavaScript y regresa el resultado
  python auto/web.py tabs | tab N           -> pestañas (ventanas emergentes) y cambiar de pestaña
  python auto/web.py back | url | wait SEG | stop
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

PUERTO = 8765
SOCK = f"http://127.0.0.1:{PUERTO}"
FISCAL = {"rfc": "VSU210923DY0", "regimen": "626", "uso": "G03"}   # como en la constancia fiscal de noviembre 2026


def servidor():
    from http.server import BaseHTTPRequestHandler, HTTPServer

    from playwright.sync_api import sync_playwright

    pw = sync_playwright().start()
    nav = pw.chromium.launch(headless=True, args=["--no-sandbox"])
    ctx = nav.new_context(viewport={"width": 1280, "height": 900}, locale="es-MX", timezone_id="America/Mexico_City",
                          user_agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
    st = {"pag": ctx.new_page()}
    ctx.on("page", lambda p: st.__setitem__("pag", p))
    CAMPOS = """() => {
      const out = [], vis = (e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
      const sel = (e) => e.id ? '#' + CSS.escape(e.id) : e.name ? e.tagName.toLowerCase() + '[name="' + e.name + '"]' : null;
      document.querySelectorAll('input,select,textarea,button,a[role=button],[type=submit]').forEach((e) => {
        if (!vis(e) || e.type === 'hidden') return;
        const r = e.getBoundingClientRect(), lab = (e.labels && e.labels[0] && e.labels[0].innerText) || e.getAttribute('aria-label') || e.placeholder || e.innerText || e.value || '';
        out.push({ tag: e.tagName.toLowerCase(), type: e.type || '', sel: sel(e), texto: String(lab).trim().slice(0, 60), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2),
          opciones: e.tagName === 'SELECT' ? [...e.options].slice(0, 40).map((o) => o.text.trim()) : undefined });
      });
      return out.slice(0, 120);
    }"""

    # Candado (Fer 28-dic: «blinda al robot de facturas»): el robot saco una factura con regimen 601. Antes de cualquier boton que mande algo se leen
    # los datos fiscales de la pagina (tambien en marcos y en listas que no son <select>); si uno no es el nuestro, el boton no se pica.
    MIRA = """([x, y, sel, foco]) => {
      const lim = (s) => String(s || '').normalize('NFD').replace(/[\\u0300-\\u036f]/g, '').replace(/\\s+/g, ' ').trim();
      let b = null;
      if (foco) b = document.activeElement; else if (sel) { try { b = document.querySelector(sel); } catch (e) { b = null; } } else if (x !== null) b = document.elementFromPoint(x, y);
      const bo = b && (b.closest('button,a,[role=button],input[type=submit],input[type=button],input[type=image]') || (foco && b.closest('form') ? b : null));
      const txt = foco && bo && !/^(BUTTON|A)$/.test(bo.tagName) ? 'enviar' : lim(bo ? (bo.innerText || bo.value || bo.getAttribute('aria-label') || bo.title || '') : '');
      const F = [];
      document.querySelectorAll('input,select,textarea,mat-select,[role=combobox],.ng-select,.select2-selection').forEach((e) => {
        if (/^(hidden|submit|button|image|checkbox|radio|password)$/.test(e.type || '')) return;
        const r = e.getBoundingClientRect(); if (!r.width && !r.height) return;
        const c = e.closest('mat-form-field,.mat-form-field,.form-group,.field,.input-group,td,label,p,li') || e.parentElement;
        const l = e.labels && e.labels[0], by = (e.getAttribute('aria-labelledby') || '').split(' ').map((i) => i && document.getElementById(i)).filter(Boolean).map((i) => i.innerText).join(' ');
        const solo = c && c.querySelectorAll('input:not([type=hidden]),select,textarea,mat-select,[role=combobox]').length <= 1;
        const cl = solo ? [...c.querySelectorAll('label,mat-label,legend,.mat-form-field-label,.label')].map((i) => i.innerText).join(' ') : '', an = c && c.tagName === 'TD' && c.previousElementSibling ? c.previousElementSibling.innerText : '';
        const pr = e.previousElementSibling && /^(LABEL|SPAN|B|STRONG|P|H\\d)$/.test(e.previousElementSibling.tagName) ? e.previousElementSibling.innerText : '';
        const nom = lim([l ? l.innerText : '', e.getAttribute('aria-label'), by, e.placeholder, e.name, e.id, e.getAttribute('formcontrolname'), cl, an, pr].join(' | ')).slice(0, 400);
        const val = lim(e.tagName === 'SELECT' ? (e.selectedOptions[0] ? e.selectedOptions[0].text + ' ' + (e.value || '') : '') : e.value !== undefined && e.tagName !== 'MAT-SELECT' ? e.value : e.innerText).slice(0, 160);
        F.push([nom, val]);
      });
      return { boton: !!bo, txt: txt.slice(0, 80), campos: F };
    }"""
    MANDA = re.compile(r"factur|gener|emit|timbr|envi|confirm|acept|continu|siguiente|guard|finaliz|proces|registr|solicit|crear|termin", re.I)

    def malos(campos):
        m = []
        for nom, val in campos:
            v = val.strip()
            if not v or re.match(r"^(-+|seleccion|elige|elija|selecciona|escoge)", v, re.I):
                continue
            if re.search(r"regimen", nom, re.I) and not re.search(r"emisor", nom, re.I):
                k = re.findall(r"\b6\d\d\b", v)
                if (k and FISCAL["regimen"] not in k) or (not k and re.search(r"[a-z]{4}", v, re.I) and not re.search(r"confianza|resico", v, re.I)):
                    m.append(f"régimen «{v[:60]}»: debe ser 626 RESICO (Régimen Simplificado de Confianza)")
            elif re.search(r"uso.{0,12}(cfdi|factura|comprobante)|cfdi.{0,6}uso", nom, re.I):
                k = re.findall(r"\b[A-Z]{1,2}\d\d\b", v.upper())
                if k and FISCAL["uso"] not in k:
                    m.append(f"uso «{v[:60]}»: debe ser G03 Gastos en general")
            elif re.search(r"\brfc\b", nom, re.I) and not re.search(r"emisor", nom, re.I):
                k = re.sub(r"[^A-Z0-9&Ñ]", "", v.upper())
                if len(k) >= 12 and FISCAL["rfc"] not in k:
                    m.append(f"RFC «{v[:20]}»: debe ser {FISCAL['rfc']}")
        return sorted(set(m))

    def campos_de(fr):
        try:
            return fr.evaluate(MIRA, [None, None, None, False])["campos"]
        except Exception:  # noqa: BLE001
            return []

    def candado(x=None, y=None, sel=None, foco=False):
        p, todos, bot = st["pag"], [], None
        css = sel if sel and not re.match(r"^\s*(text=|xpath=|//|role=)|>>|:has-text|:text", sel) else None
        for fr in p.frames:
            try:
                r = fr.evaluate(MIRA, [x if fr == p.main_frame else None, y, css, foco])
            except Exception:  # noqa: BLE001
                continue
            todos += r["campos"]
            if r["boton"]:
                bot = r["txt"]
        if sel and not css:
            bot = sel
        if bot is None and x is not None and len(p.frames) > 1:
            bot = "enviar"   # el boton puede estar dentro de un marco: se revisa por si acaso
        if bot is None or not (MANDA.search(bot) or not bot.strip()):
            return None
        m = malos(todos)
        return {"err": "CANDADO: no se picó «" + bot[:40] + "». Corrige y vuelve a picar: " + "; ".join(m)} if m else None

    def hacer(q):
        p, c, a = st["pag"], q["cmd"], q.get("a", [])
        if c == "goto":
            p.goto(a[0], wait_until="domcontentloaded", timeout=60000)
            p.wait_for_timeout(1500)
        elif c == "shot":
            ruta = a[0] if a else "/tmp/shot.png"
            p.screenshot(path=ruta)
            return {"ok": True, "archivo": ruta, "url": p.url}
        elif c == "text":
            return {"ok": True, "url": p.url, "texto": p.inner_text("body")[:8000]}
        elif c == "campos":
            return {"ok": True, "campos": p.evaluate(CAMPOS)}
        elif c == "click":
            x = candado(x=float(a[0]), y=float(a[1]))
            if x:
                return x
            p.mouse.click(float(a[0]), float(a[1]))
        elif c == "clic":
            x = candado(sel=a[0])
            if x:
                return x
            p.click(a[0], timeout=15000)
        elif c == "fill":
            p.fill(a[0], a[1], timeout=15000)
        elif c == "type":
            p.keyboard.type(a[0], delay=40)
        elif c == "key":
            x = candado(foco=True) if a[0] in ("Enter", "NumpadEnter", "Space", " ") else None
            if x:
                return x
            p.keyboard.press(a[0])
        elif c == "select":
            try:
                p.select_option(a[0], value=a[1], timeout=8000)
            except Exception:  # noqa: BLE001
                p.select_option(a[0], label=a[1], timeout=8000)
        elif c == "scroll":
            p.mouse.wheel(0, float(a[0]))
        elif c == "js":
            if re.search(r"\.click\s*\(|submit\s*\(|dispatchEvent|fetch\s*\(|XMLHttp", a[0]):
                x = malos([k for fr in p.frames for k in campos_de(fr)])
                if x:
                    return {"err": "CANDADO: corrige antes de mandar: " + "; ".join(x)}
            return {"ok": True, "r": p.evaluate(a[0])}
        elif c == "tabs":
            return {"ok": True, "tabs": [{"n": i, "url": x.url} for i, x in enumerate(ctx.pages)]}
        elif c == "tab":
            st["pag"] = ctx.pages[int(a[0])]
            st["pag"].bring_to_front()
        elif c == "back":
            p.go_back()
        elif c == "wait":
            p.wait_for_timeout(float(a[0]) * 1000)
        elif c == "url":
            return {"ok": True, "url": p.url, "titulo": p.title()}
        elif c == "stop":
            st["fin"] = True
            return {"ok": True}
        else:
            return {"err": "comando"}
        st["pag"].wait_for_timeout(800)
        return {"ok": True, "url": st["pag"].url}

    class H(BaseHTTPRequestHandler):
        def do_POST(self):
            q = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
            try:
                r = hacer(q)
            except Exception as e:  # noqa: BLE001
                r = {"err": str(e)[:600]}
            b = json.dumps(r, ensure_ascii=False).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(b)))
            self.end_headers()
            self.wfile.write(b)

        def log_message(self, *a):
            pass

    srv = HTTPServer(("127.0.0.1", PUERTO), H)
    while not st.get("fin"):
        srv.handle_request()
    nav.close()
    pw.stop()


def cliente(cmd, a):
    req = urllib.request.Request(SOCK, data=json.dumps({"cmd": cmd, "a": a}).encode(), headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.loads(r.read().decode())


def vivo():
    try:
        return cliente("url", []).get("ok")
    except Exception:  # noqa: BLE001
        return False


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    cmd, a = sys.argv[1], sys.argv[2:]
    if cmd == "_srv":
        servidor()
    elif cmd == "start":
        if not vivo():
            subprocess.Popen([sys.executable, __file__, "_srv"], stdout=open("/tmp/web.log", "a"), stderr=subprocess.STDOUT, start_new_session=True)
            for _ in range(60):
                time.sleep(1)
                if vivo():
                    break
        print(json.dumps({"ok": vivo()}))
    else:
        r = cliente(cmd, a)
        print(json.dumps(r, ensure_ascii=False))
        sys.exit(0 if r.get("ok") else 1)
