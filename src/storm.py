#!/usr/bin/env python3
"""Storm apps for Linux (TickStorm, PolyStorm, ForexStorm, FiveStorm, ForecastStorm) - made for Blank OS.

  storm serve        small local server (127.0.0.1:8791): serves the apps and does the jobs
                     the Android app did natively (web requests, the OANDA price stream, saved key)
  storm open <app>   opens the app in its own window; when you close the window and the engine
                     (or a Lab bot) was running, it keeps running invisibly in the background
  storm stop <app>   stops a background engine
  storm status       shows what is running

Paper trading only: nothing is ever sent to an exchange or Polymarket.
"""
import json, os, signal, subprocess, sys, threading, time, urllib.request, urllib.error, shutil
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs

PORT = 8791
HOME = os.path.expanduser("~")
BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HOME, ".local", "share", "storm")
PROF = os.path.join(HOME, ".config", "storm")
STATE = os.path.join(DATA, "state.json")
APPS = {"tickstorm": "TickStorm", "polystorm": "PolyStorm", "forexstorm": "ForexStorm", "fivestorm": "FiveStorm", "forecaststorm": "ForecastStorm"}
ALLOW = ("api.kraken.com", "api.exchange.coinbase.com", "gamma-api.polymarket.com", "data-api.polymarket.com",
         "clob.polymarket.com", "api-fxpractice.oanda.com", "api-fxtrade.oanda.com",
         "stream-fxpractice.oanda.com", "stream-fxtrade.oanda.com",
         "api.elections.kalshi.com", "external-api.kalshi.com", "query1.finance.yahoo.com", "query2.finance.yahoo.com")
if os.environ.get("STORM_TEST_HOST"):
    ALLOW = ALLOW + (os.environ["STORM_TEST_HOST"],)
os.makedirs(DATA, exist_ok=True)
LOCK = threading.Lock()


def load_state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except Exception:
        return {"running": {}, "prefs": {}}


def save_state(st):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(st, f)
    os.chmod(tmp, 0o600)          # holds the OANDA key: owner only
    os.replace(tmp, STATE)


def allowed(url):
    try:
        u = urlparse(url)
        return u.scheme in ("https", "http") and u.hostname in ALLOW and (u.scheme == "https" or os.environ.get("STORM_TEST_HOST"))
    except Exception:
        return False


NATIVE_JS = r"""/* Linux stand-in for the Android bridge: the local Storm server does the native jobs. */
(function(){
  var APP=%(app)s, sid=0, streams={};
  function call(fn,args){try{if(typeof window[fn]==='function')window[fn].apply(window,args)}catch(e){}}
  function post(path,obj){return fetch(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(obj)})}
  function req(method,url,headers,body,id){
    post('/native/http',{url:url,method:method||'GET',headers:headers||{},body:body||''}).then(function(r){return r.json()})
      .then(function(j){call('tsHttp',[id,j.code,j.body])}).catch(function(e){call('tsHttp',[id,0,String(e)])})}
  window.Android={
    httpGet:function(url,id){req('GET',url,{},'',id)},
    httpReq:function(method,url,headersJson,body,id){var h={};try{h=JSON.parse(headersJson||'{}')}catch(e){}req(method,url,h,body,id)},
    streamStart:function(url,token,id){
      var es=new EventSource('/native/stream?url='+encodeURIComponent(url)+'&token='+encodeURIComponent(token));streams[id]=es;
      es.onmessage=function(e){call('tsStream',[id,e.data])};
      es.addEventListener('end',function(e){var d={};try{d=JSON.parse(e.data)}catch(x){}es.close();if(streams[id]){delete streams[id];call('tsStreamEnd',[id,d.code||0,d.msg||''])}});
      es.onerror=function(){if(es.readyState===2&&streams[id]){delete streams[id];call('tsStreamEnd',[id,0,'connection lost'])}}},
    streamStop:function(id){var es=streams[id];delete streams[id];if(es)es.close()},
    prefGet:function(k){try{var x=new XMLHttpRequest();x.open('GET','/native/pref?app='+APP+'&k='+encodeURIComponent(k),false);x.send();return x.status===200?x.responseText:''}catch(e){return ''}},
    prefSet:function(k,v){post('/native/pref',{app:APP,k:k,v:v||''})},
    bg:function(on){if(window.parent===window)post('/native/bg',{app:APP,on:!!on})},
    status:function(t){},bars:function(){},batteryOk:function(){return true},askBattery:function(){}
  };
})();
"""


class H(BaseHTTPRequestHandler):
    server_version = "Storm/1"

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="application/json", extra=None):
        b = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(b)

    def _json(self):
        n = int(self.headers.get("Content-Length") or 0)
        try:
            return json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            return {}

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        parts = [p for p in u.path.split("/") if p]
        if u.path == "/health":
            return self._send(200, "ok", "text/plain")
        if u.path == "/native.js":
            app = (q.get("app") or [""])[0]
            return self._send(200, NATIVE_JS % {"app": json.dumps(app)}, "application/javascript")
        if u.path == "/native/pref":
            st = load_state()
            k = (q.get("app") or [""])[0] + ":" + (q.get("k") or [""])[0]
            return self._send(200, st.get("prefs", {}).get(k, ""), "text/plain")
        if u.path == "/native/stream":
            return self.stream(q)
        if u.path == "/":
            links = "".join(f'<p><a href="/{k}/">{v}</a></p>' for k, v in APPS.items())
            return self._send(200, f"<!doctype html><title>Storm</title><body style='font:16px sans-serif;padding:20px'>{links}", "text/html")
        if len(parts) >= 1 and parts[0] in APPS:
            f = os.path.join(BASE, "apps", parts[0] + ".html")
            try:
                html = open(f, encoding="utf-8").read()
            except OSError:
                return self._send(404, "missing app", "text/plain")
            tag = f'<script src="/native.js?app={parts[0]}"></script>'
            i = html.find("<head>")
            html = html[:i + 6] + tag + html[i + 6:] if i >= 0 else tag + html
            return self._send(200, html, "text/html; charset=utf-8")
        return self._send(404, "not found", "text/plain")

    def do_POST(self):
        u = urlparse(self.path)
        j = self._json()
        if u.path == "/native/http":
            url = j.get("url", "")
            if not allowed(url):
                return self._send(200, json.dumps({"code": 0, "body": "blocked"}))
            h = {k: v for k, v in (j.get("headers") or {}).items() if isinstance(v, str)}
            h.setdefault("User-Agent", "Mozilla/5.0 (X11; Linux x86_64) Storm/1")
            data = j.get("body") or None
            method = (j.get("method") or "GET").upper()
            req = urllib.request.Request(url, data=data.encode() if data and method != "GET" else None, headers=h, method=method)
            try:
                with urllib.request.urlopen(req, timeout=30) as r:
                    code, body = r.status, r.read().decode("utf-8", "replace")
            except urllib.error.HTTPError as e:
                code, body = e.code, e.read().decode("utf-8", "replace")
            except Exception as e:
                code, body = 0, str(e)
            return self._send(200, json.dumps({"code": code, "body": body}))
        if u.path == "/native/pref":
            with LOCK:
                st = load_state()
                st.setdefault("prefs", {})[f"{j.get('app', '')}:{j.get('k', '')}"] = j.get("v", "")
                save_state(st)
            return self._send(200, "{}")
        if u.path == "/native/bg":
            app = j.get("app")
            if app in APPS:
                with LOCK:
                    st = load_state()
                    st.setdefault("running", {})[app] = bool(j.get("on"))
                    save_state(st)
            return self._send(200, "{}")
        return self._send(404, "{}")

    def stream(self, q):
        """OANDA price stream -> Server-Sent Events, one JSON line per message."""
        url = (q.get("url") or [""])[0]
        tok = (q.get("token") or [""])[0]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()

        def ev(data, name=None):
            out = (f"event: {name}\n" if name else "") + "".join(f"data: {ln}\n" for ln in data.split("\n")) + "\n"
            self.wfile.write(out.encode())
            self.wfile.flush()
        if not allowed(url):
            try:
                ev(json.dumps({"code": 0, "msg": "blocked"}), "end")
            except Exception:
                pass
            return
        code, msg = 0, "ended"
        try:
            req = urllib.request.Request(url, headers={"Authorization": "Bearer " + tok, "Accept-Datetime-Format": "UNIX",
                                                       "User-Agent": "Storm/1 (Linux)"})
            with urllib.request.urlopen(req, timeout=20) as r:   # OANDA sends a heartbeat every 5 s
                code = r.status
                for line in r:
                    line = line.decode("utf-8", "replace").strip()
                    if line:
                        ev(line)
        except urllib.error.HTTPError as e:
            code, msg = e.code, e.read().decode("utf-8", "replace")[:300]
        except (BrokenPipeError, ConnectionResetError):
            return                                      # the app closed the stream itself
        except Exception as e:
            msg = str(e)
        try:
            ev(json.dumps({"code": code, "msg": msg}), "end")
        except Exception:
            pass


# ------------------------------------------------------------------ windows and background engines
def chromium():
    for c in ("chromium", "chromium-browser", "google-chrome-stable", "google-chrome"):
        p = shutil.which(c)
        if p:
            return p
    sys.exit("Storm needs Chromium (on Blank OS it is already installed).")


COMMON = ["--no-first-run", "--noerrdialogs", "--password-store=basic", "--test-type",
          "--disable-background-timer-throttling", "--disable-renderer-backgrounding",
          "--disable-backgrounding-occluded-windows", "--autoplay-policy=no-user-gesture-required"]


def url_of(app):
    return f"http://127.0.0.1:{PORT}/{app}/"


def pidfile(app):
    return os.path.join(DATA, app + ".engine.pid")


def engine_pid(app):
    try:
        pid = int(open(pidfile(app)).read().strip())
        os.kill(pid, 0)
        return pid
    except Exception:
        return None


def stop_engine(app):
    pid = engine_pid(app)
    if pid:
        try:
            os.killpg(pid, signal.SIGTERM)
        except Exception:
            try:
                os.kill(pid, signal.SIGTERM)
            except Exception:
                pass
        for _ in range(50):                    # wait until Chromium lets go of the profile
            time.sleep(0.1)
            if not engine_pid(app):
                break
    try:
        os.remove(pidfile(app))
    except OSError:
        pass
    lock = os.path.join(PROF, app, "SingletonLock")
    for _ in range(30):
        if not os.path.lexists(lock):
            break
        time.sleep(0.1)


def start_engine(app):
    if engine_pid(app):
        return
    os.makedirs(os.path.join(PROF, app), exist_ok=True)
    p = subprocess.Popen([chromium(), "--headless=new", f"--user-data-dir={os.path.join(PROF, app)}", *COMMON, url_of(app)],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    open(pidfile(app), "w").write(str(p.pid))


def server_up():
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=1) as r:
            return r.status == 200
    except Exception:
        return False


def ensure_server():
    if server_up():
        return
    subprocess.Popen([sys.executable, os.path.abspath(__file__), "serve"], stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)
    for _ in range(50):
        if server_up():
            return
        time.sleep(0.1)


def open_app(app):
    ensure_server()
    stop_engine(app)                            # the window takes over from the background engine
    os.makedirs(os.path.join(PROF, app), exist_ok=True)
    args = [chromium(), f"--app={url_of(app)}", f"--class=Storm-{app}", f"--user-data-dir={os.path.join(PROF, app)}",
            "--window-size=430,900", *COMMON]
    if os.environ.get("WAYLAND_DISPLAY"):
        args += ["--ozone-platform=wayland", "--enable-features=UseOzonePlatform"]
    subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if load_state().get("running", {}).get(app):
        time.sleep(1.0)
        start_engine(app)                       # window closed while trading: keep going in the background


def serve():
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    srv.daemon_threads = True
    def resume():                               # after a restart, bring back engines that were running
        time.sleep(3)
        for app, on in load_state().get("running", {}).items():
            if on and app in APPS:
                start_engine(app)
    if "--no-resume" not in sys.argv:
        threading.Thread(target=resume, daemon=True).start()
    print(f"Storm server on http://127.0.0.1:{PORT}", flush=True)
    srv.serve_forever()


def main():
    a = sys.argv[1:]
    if not a or a[0] in ("-h", "--help", "help"):
        print(__doc__)
    elif a[0] == "serve":
        serve()
    elif a[0] == "open" and len(a) > 1 and a[1] in APPS:
        open_app(a[1])
    elif a[0] == "stop" and len(a) > 1 and a[1] in APPS:
        with LOCK:
            st = load_state(); st.setdefault("running", {})[a[1]] = False; save_state(st)
        stop_engine(a[1]); print(APPS[a[1]] + " background engine stopped.")
    elif a[0] == "status":
        st = load_state().get("running", {})
        print("Server:", "running" if server_up() else "not running")
        for k, v in APPS.items():
            print(f"{v}: engine {'trading' if st.get(k) else 'stopped'}; background {'on (pid %s)' % engine_pid(k) if engine_pid(k) else 'off'}")
    else:
        print(__doc__)


if __name__ == "__main__":
    main()
