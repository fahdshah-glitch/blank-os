#!/usr/bin/env python3
"""Blank OS root helper (repair mode and saving).

Runs as root, listens only on 127.0.0.1:8091. Every request must carry the token in
/run/blank-helper.token, which only root and the 'blank' user can read. The brain calls
this only after the owner has approved the exact command on screen.
Standard library only, so it keeps working even if Blank's own Python packages break.
"""
import json
import os
import pwd
import re
import secrets
import shutil
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN_FILE = "/run/blank-helper.token"
LOG_FILE = "/var/log/blank-repair.log"
TOKEN = secrets.token_hex(32)


def write_token():
    fd = os.open(TOKEN_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.write(fd, TOKEN.encode())
    os.close(fd)
    try:
        os.chown(TOKEN_FILE, pwd.getpwnam("blank").pw_uid, 0)
    except KeyError:
        pass


def log(line):
    try:
        with open(LOG_FILE, "a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + line + "\n")
    except OSError:
        pass


def run(cmd, timeout):
    log("RUN " + cmd)
    try:
        p = subprocess.run(["bash", "-lc", cmd], capture_output=True, text=True,
                           timeout=timeout, errors="replace")
        out = (p.stdout or "") + (p.stderr or "")
        code = p.returncode
    except subprocess.TimeoutExpired as e:
        out = ((e.stdout or b"").decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or ""))
        out += f"\n[stopped: took longer than {timeout} seconds]"
        code = 124
    except Exception as e:  # noqa: BLE001
        out, code = f"{type(e).__name__}: {e}", 1
    log(f"EXIT {code}")
    if len(out) > 8000:
        out = out[:2000] + "\n[... middle cut ...]\n" + out[-6000:]
    return {"code": code, "out": out}


# ---------------------------------------------------------------- family members' real Linux accounts
# kid   -> kid-<id>    private home that the owner's screen can also read (parent oversight), small app list
# adult -> adult-<id>  fully private home (mode 700), wider app list, no admin rights
# guest -> guest       private home that is wiped every time the guest leaves
ID_RE = re.compile(r"^[a-z0-9]{1,12}$")
KINDS = ("kid", "adult", "guest")
FOLDERS = ("Documents", "Pictures", "Music", "Videos", "Downloads", "Captures")
MEDIA_ROOT = "/media/blank"


def drives_mounted():
    try:
        return sorted(n for n in os.listdir(MEDIA_ROOT) if os.path.ismount(os.path.join(MEDIA_ROOT, n)))
    except OSError:
        return []

KID_APPS = {"chromium", "mpv", "xdg-open", "libreoffice", "soffice", "evince", "eog", "feh"}
ADULT_APPS = KID_APPS | {"google-chrome-stable", "google-chrome", "pcmanfm", "vlc"}


def _sh(args, timeout=60):
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=timeout, errors="replace")
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except Exception as e:  # noqa: BLE001
        return 1, f"{type(e).__name__}: {e}"


def _acct(kind, ident):
    """-> (user, home) or None when the request is not a valid account."""
    if kind not in KINDS:
        return None
    if kind == "guest":
        return "guest", "/home/guest"
    if not ID_RE.match(ident or ""):
        return None
    return f"{kind}-{ident}", f"/home/{kind}-{ident}"


def _make_folders(user, home, group):
    for d in FOLDERS:
        os.makedirs(f"{home}/{d}", exist_ok=True)
        _sh(["chown", f"{user}:{group}", f"{home}/{d}"])


def acct_user(kind, ident, action):
    """Create, wipe or remove a family member's Linux account: own home, no password, no admin rights."""
    a = _acct(kind, ident)
    if not a:
        return {"ok": False, "error": "bad name"}
    user, home = a
    try:
        pwd.getpwnam("blank")
    except KeyError:
        return {"ok": False, "error": "no blank user"}
    if action in ("add", "wipe"):
        if action == "wipe" and kind != "guest":
            return {"ok": False, "error": "only the guest account is wiped"}
        exists = True
        try:
            pwd.getpwnam(user)
        except KeyError:
            exists = False
        if not exists:
            code, out = _sh(["useradd", "-m", "-d", home, "-s", "/usr/sbin/nologin", "-G", "audio,video", user])
            if code:
                log("ACCT add failed: " + out)
                return {"ok": False, "error": out[-200:]}
        if action == "wipe":                                   # forget everything the guest did
            _sh(["pkill", "-u", user])
            time.sleep(0.5)
            _sh(["find", home, "-mindepth", "1", "-delete"])
        _sh(["passwd", "-l", user])                      # nobody can type a password for it
        _sh(["gpasswd", "-d", user, "sudo"])             # make sure there are no admin rights
        _sh(["chmod", "750", "/home/blank"])             # nobody else can look inside the owner's home
        if kind == "kid":    # the owner's screen (group 'blank') may see in; nobody else
            _sh(["chown", f"{user}:blank", home]); _sh(["chmod", "2770", home])
            _make_folders(user, home, "blank")
            for d in FOLDERS:
                _sh(["chmod", "2770", f"{home}/{d}"])
        else:                # adults and the guest: completely private
            _sh(["chown", f"{user}:{user}", home]); _sh(["chmod", "700", home])
            _make_folders(user, home, user)
        log(f"ACCT {action} {user}")
        return {"ok": True, "user": user}
    if action == "del":
        if kind == "guest":
            return {"ok": False, "error": "keep the guest account"}
        _sh(["pkill", "-u", user])
        code, out = _sh(["userdel", "-r", user])
        log(f"ACCT removed {user} ({code})")
        return {"ok": True}
    return {"ok": False, "error": "unknown action"}


def _under(path, home):
    try:
        return os.path.realpath(path).startswith(home + "/")
    except Exception:  # noqa: BLE001
        return False


def acct_run(kind, ident, argv):
    """Start an allowed program as the person's own user, on the same screen and sound."""
    a = _acct(kind, ident)
    if not a or not isinstance(argv, list) or not argv:
        return {"ok": False, "error": "bad request"}
    user, home = a
    try:
        pwd.getpwnam(user)
    except KeyError:
        return {"ok": False, "error": "no such account"}
    argv = [str(x) for x in argv]
    exe = os.path.basename(argv[0])
    allowed = KID_APPS if kind == "kid" else ADULT_APPS
    if exe not in allowed or shutil.which(exe) is None:
        return {"ok": False, "error": "that program is not allowed for this account"}
    for x in argv[1:]:                                   # any file given must be inside their own home
        if x.startswith("/") and not _under(x, home) and not x.startswith(("/usr/share/", "/dev/null")):
            return {"ok": False, "error": "file outside the account's folders"}
    env = {}
    try:
        for line in open("/run/blank/session-env" if os.path.exists("/run/blank/session-env") else "/run/blank-session-env"):
            k, _, v = line.strip().partition("=")
            if k in ("WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "DISPLAY", "XDG_SESSION_TYPE", "PULSE_SERVER"):
                env[k] = v
    except OSError:
        pass
    rt = env.get("XDG_RUNTIME_DIR") or "/run/user/%d" % pwd.getpwnam("blank").pw_uid
    # Let the program draw on the screen and play sound (only these few doors, only for this person).
    if shutil.which("setfacl"):
        _sh(["setfacl", "-m", f"u:{user}:x", rt])
        for sub in (env.get("WAYLAND_DISPLAY", "wayland-0"), "pipewire-0", "pulse", "pulse/native"):
            path = os.path.join(rt, sub)
            if os.path.exists(path):
                _sh(["setfacl", "-m", f"u:{user}:" + ("rwx" if os.path.isdir(path) else "rw"), path])
    env.update({"HOME": home, "XDG_RUNTIME_DIR": rt, "USER": user, "LOGNAME": user,
                "XDG_CONFIG_HOME": home + "/.config", "XDG_CACHE_HOME": home + "/.cache",
                "PATH": "/usr/local/bin:/usr/bin:/bin"})
    env.setdefault("WAYLAND_DISPLAY", "wayland-0")
    if os.path.exists(os.path.join(rt, "pulse/native")) and "PULSE_SERVER" not in env:
        env["PULSE_SERVER"] = "unix:" + os.path.join(rt, "pulse/native")
    cmd = ["runuser", "-u", user, "--", "sh", "-c", 'umask 077; exec "$@"', "acct-run"] + argv
    if kind == "kid":
        cmd[6] = 'umask 007; exec "$@"'
    log(f"ACCTRUN {user} {exe}")
    try:
        try:
            errf = open("/run/blank-acct-run.log", "ab")
            errf.write(("\n--- %s %s %s\n" % (time.strftime("%H:%M:%S"), user, exe)).encode())
        except OSError:
            errf = subprocess.DEVNULL
        subprocess.Popen(["env", "-i"] + [f"{k}={v}" for k, v in env.items()] + cmd, cwd=home,
                         stdout=subprocess.DEVNULL, stderr=errf, start_new_session=True)
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "error": f"{type(e).__name__}: {e}"}
    return {"ok": True}


IMG_EXT = {".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp", ".heic"}
VID_EXT = {".mp4", ".mkv", ".mov", ".avi", ".webm"}
AUD_EXT = {".mp3", ".wav", ".flac", ".ogg", ".m4a"}
SHARE_MAX = 20 * 1024 * 1024 * 1024        # 20 GB ceiling; below this, the real limit is free disk space (checked per copy)
UPLOAD_DIR = "/opt/blank-os/state/uploads"


def _owner_or_acct(kind, ident):
    if kind == "owner":
        return "blank", "/home/blank"
    return _acct(kind, ident)


def _ext_folder(name):
    e = os.path.splitext(name)[1].lower()
    return "Pictures" if e in IMG_EXT else "Videos" if e in VID_EXT else "Music" if e in AUD_EXT else "Documents"


def acct_share(fk, fi, tk, ti, name, path, latest, sender_name):
    """Copy one file from one person's home into another's (a 'From <name>' folder). Only this root helper can write
    into a private home, so the copy is made here and handed over to the receiver."""
    a, b = _owner_or_acct(fk, fi), _owner_or_acct(tk, ti)
    if not a or not b or tk == "guest" or fk == "guest" or (fk, fi) == (tk, ti):
        return {"ok": False, "error": "bad request"}
    src = None
    if path:
        if not os.path.isabs(str(path)):
            path = _fs_full(a, path) or ""
        rp = os.path.realpath(str(path))
        if rp.startswith(os.path.realpath(a[1]) + os.sep) or rp.startswith(UPLOAD_DIR + os.sep):
            src = rp
    else:
        want = (name or "").lower().strip()
        found = []
        for d in FOLDERS:
            base = os.path.join(a[1], d)
            for root, _dirs, files in os.walk(base):
                if root[len(base):].count(os.sep) > 2:
                    continue
                for f in files:
                    full = os.path.join(root, f)
                    if os.path.islink(full):
                        continue
                    e = os.path.splitext(f)[1].lower()
                    kindok = (latest == "photo" and e in IMG_EXT) or (latest == "video" and e in VID_EXT) \
                        or (latest == "song" and e in AUD_EXT) or (latest == "file")
                    if (latest and kindok) or (want and want in f.lower()):
                        try:
                            found.append((os.path.getmtime(full), full))
                        except OSError:
                            pass
        if found:
            src = max(found)[1]
    if not src or not os.path.isfile(src) or os.path.islink(src):
        return {"ok": False, "error": "not found"}
    size = os.path.getsize(src)
    if size > SHARE_MAX:
        return {"ok": False, "error": "too big"}
    tuser, thome = b
    try:            # the real limit: the copy must fit, with 1 GB to spare so the laptop never fills up
        if shutil.disk_usage(thome).free < size + 1024 ** 3:
            return {"ok": False, "error": "no space", "need_gb": round(size / 1024 ** 3, 1)}
    except OSError:
        pass
    safe = "".join(ch for ch in (sender_name or "Someone") if ch.isalnum() or ch in " -_")[:20].strip() or "Someone"
    leaf = os.path.basename(src).replace("/", "_")
    folder = _ext_folder(leaf)
    dest_dir = os.path.join(thome, folder, f"From {safe}")
    os.makedirs(dest_dir, exist_ok=True)
    dest = os.path.join(dest_dir, leaf)
    n = 1
    while os.path.exists(dest):
        n += 1
        stem, ext = os.path.splitext(leaf)
        dest = os.path.join(dest_dir, f"{stem} ({n}){ext}")
    shutil.copyfile(src, dest)
    grp = "blank" if tk in ("kid", "owner") else tuser
    _sh(["chown", "-R", f"{tuser}:{grp}", dest_dir])
    _sh(["chmod", "2770" if tk == "kid" else "700", dest_dir])
    _sh(["chmod", "660" if tk == "kid" else "600", dest])
    return {"ok": True, "name": os.path.basename(dest), "folder": f"{folder}/From {safe}"}


PIC_EXT = {".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp"}
PIC_DIRS = ("Pictures", "Downloads")


def acct_pics(kind, ident):
    """The newest pictures in this person's own Pictures and Downloads (for choosing a profile photo)."""
    a = _owner_or_acct(kind, ident)
    if not a:
        return {"ok": False, "pics": []}
    found = []
    for d in PIC_DIRS:
        base = os.path.join(a[1], d)
        for root, _dirs, files in os.walk(base):
            if root[len(base):].count(os.sep) > 2:
                continue
            for f in files:
                full = os.path.join(root, f)
                if os.path.splitext(f)[1].lower() in PIC_EXT and not os.path.islink(full):
                    try:
                        if os.path.getsize(full) <= 6 * 1024 * 1024:
                            found.append((os.path.getmtime(full), os.path.relpath(full, a[1])))
                    except OSError:
                        pass
    found.sort(reverse=True)
    return {"ok": True, "pics": [r for _t, r in found[:40]]}


def acct_pic(kind, ident, rel):
    """One picture's bytes (base64), only from inside that person's own Pictures or Downloads."""
    import base64
    a = _owner_or_acct(kind, ident)
    if not a or not rel:
        return {"ok": False}
    full = os.path.join(a[1], str(rel))
    rp = os.path.realpath(full)
    okdir = any(rp.startswith(os.path.realpath(os.path.join(a[1], d)) + os.sep) for d in PIC_DIRS)
    if not okdir or os.path.islink(full) or os.path.splitext(rp)[1].lower() not in PIC_EXT or not os.path.isfile(rp) \
            or os.path.getsize(rp) > 6 * 1024 * 1024:
        return {"ok": False}
    with open(rp, "rb") as f:
        return {"ok": True, "b64": base64.b64encode(f.read()).decode(), "ext": os.path.splitext(rp)[1].lower()}


FS_MEDIA = VID_EXT | AUD_EXT
FS_DOCS = {".pdf", ".txt", ".md", ".doc", ".docx", ".odt", ".xls", ".xlsx", ".ods", ".csv", ".ppt", ".pptx", ".odp", ".rtf"}


def _ug(kind, user):
    return (user, "blank") if kind in ("kid", "owner") else (user, user)


def _fs_full(a, rel, allow_root=False):
    """Absolute path for a folder/file inside the person's five standard folders, or None."""
    rel = str(rel or "").strip("/")
    parts = [p for p in rel.split("/") if p]
    if any(p in ("..", ".") or "\\" in p or "\0" in p for p in parts):
        return None
    if not parts:
        return a[1] if allow_root else None
    if parts[0] == "Drives":
        # plugged-in USB sticks / SD cards / external drives, mounted by Blank under /media/blank
        if len(parts) < 2:
            return None
        mnt = os.path.join(MEDIA_ROOT, parts[1])
        if not os.path.ismount(mnt):
            return None
        full = os.path.join(mnt, *parts[2:])
        rp = os.path.realpath(full)
        return full if (rp == os.path.realpath(mnt) or rp.startswith(os.path.realpath(mnt) + os.sep)) else None
    if parts[0] not in FOLDERS:
        return None
    full = os.path.join(a[1], *parts)
    base = os.path.realpath(os.path.join(a[1], parts[0]))
    rp = os.path.realpath(full)
    if rp != base and not rp.startswith(base + os.sep):
        return None
    return full


def _fs_kind(name, isdir):
    e = os.path.splitext(name)[1].lower()
    return "dir" if isdir else "image" if e in PIC_EXT else "media" if e in FS_MEDIA else "doc" if e in FS_DOCS else "file"


def _clean_leaf(n):
    n = "".join(ch for ch in str(n or "") if ch not in '/\\\0').strip().strip(".")
    return n[:80]


def _unique_name(folder, base):
    dest, n = os.path.join(folder, base), 1
    stem, ext = os.path.splitext(base)
    while os.path.lexists(dest):
        n += 1
        dest = os.path.join(folder, f"{stem} ({n}){ext}")
    return dest


def _fs_transfer(kind, a, dest_rel, extra):
    """Copy or move files/folders into another folder (all inside the person's own five folders)."""
    user, home = a
    dfull = _fs_full(a, dest_rel)
    if not dfull or not os.path.isdir(dfull) or os.path.islink(dfull) or str(dest_rel).strip("/") == "Drives":
        return {"ok": False, "error": "I can't put things there."}
    move = bool(extra.get("move"))
    srcs = extra.get("srcs") or []
    done = skipped = 0
    results = []
    drp = os.path.realpath(dfull)
    for r in list(srcs)[:200]:
        r = str(r).strip("/")
        full = _fs_full(a, r)
        if not full or r.count("/") < (2 if r.startswith("Drives") and move else 1) or not os.path.lexists(full) or os.path.islink(full):
            skipped += 1
            continue
        srp = os.path.realpath(full)
        if os.path.isdir(full) and (drp == srp or drp.startswith(srp + os.sep)):
            skipped += 1          # a folder can't go inside itself
            continue
        if move and os.path.dirname(srp) == drp:
            continue              # already there
        try:
            dest = _unique_name(dfull, os.path.basename(full))
            if move:
                shutil.move(full, dest)
            elif os.path.isdir(full):
                shutil.copytree(full, dest, symlinks=False,
                                ignore=lambda d, names: [n for n in names if os.path.islink(os.path.join(d, n))])
            else:
                shutil.copy2(full, dest)
            _sh(["chown", "-R", "%s:%s" % _ug(kind, user), dest])
            done += 1
            results.append({"from": r, "to": str(dest_rel).strip("/") + "/" + os.path.basename(dest)})
        except Exception:
            skipped += 1
    return {"ok": done > 0 or skipped == 0, "done": done, "skipped": skipped, "results": results}


def _touches_drives(rel, extra):
    paths = [str(rel or "")] + [str(x) for x in ((extra or {}).get("srcs") or [])] + [str((extra or {}).get("to") or "")]
    return any(p.strip("/").split("/")[0] == "Drives" for p in paths)


def acct_fs(kind, ident, op, rel, name, extra=None):
    a = _owner_or_acct(kind, ident)
    if not a:
        return {"ok": False, "error": "bad request"}
    if kind == "kid" and _touches_drives(rel, extra):
        return {"ok": False, "error": "Ask a grown-up to open USB drives."}
    user, home = a
    if op == "ls":
        if not str(rel or "").strip("/"):
            items = []
            for d in FOLDERS:
                os.makedirs(os.path.join(home, d), exist_ok=True)
                _sh(["chown", "%s:%s" % _ug(kind, user), os.path.join(home, d)])
                items.append({"name": d, "rel": d, "kind": "dir", "root": True})
            if kind != "kid" and drives_mounted():
                items.append({"name": "Drives", "rel": "Drives", "kind": "dir", "root": True})
            return {"ok": True, "path": "", "items": items}
        if str(rel).strip("/") == "Drives":
            if kind == "kid":
                return {"ok": False, "error": "not found"}
            items = []
            for n in drives_mounted():
                try:
                    st = os.statvfs(os.path.join(MEDIA_ROOT, n))
                    free = st.f_bavail * st.f_frsize
                except OSError:
                    free = 0
                items.append({"name": n, "rel": "Drives/" + n, "kind": "dir", "root": True, "free": free})
            return {"ok": True, "path": "Drives", "items": items}
        full = _fs_full(a, rel)
        if not full or not os.path.isdir(full):
            return {"ok": False, "error": "not found"}
        items = []
        try:
            names = os.listdir(full)
        except OSError:
            names = []
        for n in names:
            fp = os.path.join(full, n)
            if n.startswith(".") or os.path.islink(fp):
                continue
            try:
                st = os.stat(fp)
            except OSError:
                continue
            isdir = os.path.isdir(fp)
            items.append({"name": n, "rel": f"{str(rel).strip('/')}/{n}", "kind": _fs_kind(n, isdir), "size": 0 if isdir else st.st_size, "mtime": int(st.st_mtime)})
        items.sort(key=lambda x: (x["kind"] != "dir", x["name"].lower()))
        return {"ok": True, "path": str(rel).strip("/"), "items": items[:600]}
    if op == "stat":
        full = _fs_full(a, rel)
        if not full or not os.path.exists(full) or os.path.islink(full):
            return {"ok": False}
        return {"ok": True, "abs": full, "kind": _fs_kind(os.path.basename(full), os.path.isdir(full))}
    if op == "transfer":
        return _fs_transfer(kind, a, rel, extra or {})
    if op == "restore":
        # undo a delete: put the item back where it came from (rel = its name in the Trash, extra.to = old path)
        tname = os.path.basename(str(rel or ""))
        tfile = os.path.join(home, ".local/share/Trash/files", tname)
        orig = str((extra or {}).get("to") or "").strip("/")
        parent = _fs_full(a, orig.rsplit("/", 1)[0]) if orig.count("/") >= 1 else None
        if not tname or not os.path.lexists(tfile) or os.path.islink(tfile) or not parent:
            return {"ok": False, "error": "can't bring that back"}
        os.makedirs(parent, exist_ok=True)
        dest = _unique_name(parent, os.path.basename(orig))
        shutil.move(tfile, dest)
        try:
            os.remove(os.path.join(home, ".local/share/Trash/info", tname + ".trashinfo"))
        except OSError:
            pass
        _sh(["chown", "-R", "%s:%s" % _ug(kind, user), dest])
        return {"ok": True, "rel": orig.rsplit("/", 1)[0] + "/" + os.path.basename(dest)}
    leaf = _clean_leaf(name)
    if op == "mkdir":
        full = _fs_full(a, rel)
        if not full or not os.path.isdir(full) or not leaf:
            return {"ok": False, "error": "bad folder"}
        dest = os.path.join(full, leaf)
        if os.path.exists(dest):
            return {"ok": False, "error": "That name is already used."}
        os.makedirs(dest)
        _sh(["chown", "%s:%s" % _ug(kind, user), dest])
        _sh(["chmod", "2770" if kind == "kid" else "700", dest])
        return {"ok": True}
    if op == "rename":
        full = _fs_full(a, rel)
        if not full or str(rel).strip("/").count("/") < (2 if str(rel).startswith("Drives") else 1) \
                or not os.path.exists(full) or os.path.islink(full) or not leaf:
            return {"ok": False, "error": "can't rename that"}
        dest = os.path.join(os.path.dirname(full), leaf)
        if os.path.exists(dest):
            return {"ok": False, "error": "That name is already used."}
        os.rename(full, dest)
        return {"ok": True, "rel": str(rel).strip("/").rsplit("/", 1)[0] + "/" + leaf}
    if op == "trash" and str(rel).strip("/").startswith("Drives/"):
        full = _fs_full(a, rel)
        if not full or str(rel).strip("/").count("/") < 2 or not os.path.lexists(full) or os.path.islink(full):
            return {"ok": False, "error": "can't delete that"}
        mnt = os.path.join(MEDIA_ROOT, str(rel).strip("/").split("/")[1])
        tdir = os.path.join(mnt, ".Blank-Trash")
        os.makedirs(tdir, exist_ok=True)
        shutil.move(full, _unique_name(tdir, os.path.basename(full)))
        return {"ok": True, "trash": None, "orig": str(rel).strip("/"), "text": "Moved to the drive's own trash folder (.Blank-Trash)."}
    if op == "trash":
        full = _fs_full(a, rel)
        if not full or str(rel).strip("/").count("/") < 1 or not os.path.exists(full) or os.path.islink(full):
            return {"ok": False, "error": "can't delete that"}
        import urllib.parse, datetime
        tdir = os.path.join(home, ".local/share/Trash")
        os.makedirs(os.path.join(tdir, "files"), exist_ok=True)
        os.makedirs(os.path.join(tdir, "info"), exist_ok=True)
        base = os.path.basename(full)
        dest, n = os.path.join(tdir, "files", base), 1
        while os.path.exists(dest):
            n += 1
            dest = os.path.join(tdir, "files", f"{base} ({n})")
        shutil.move(full, dest)
        with open(os.path.join(tdir, "info", os.path.basename(dest) + ".trashinfo"), "w") as f:
            f.write("[Trash Info]\nPath=%s\nDeletionDate=%s\n" % (urllib.parse.quote(full, safe="/"), datetime.datetime.now().strftime("%Y-%m-%dT%H:%M:%S")))
        _sh(["chown", "-R", "%s:%s" % _ug(kind, user), os.path.join(home, ".local/share/Trash")])
        return {"ok": True, "trash": os.path.basename(dest), "orig": str(rel).strip("/")}
    return {"ok": False, "error": "unknown"}


def acct_fsfile(kind, ident, rel):
    """A picture's bytes for the Files screen's thumbnails (inside the five standard folders only)."""
    import base64
    a = _owner_or_acct(kind, ident)
    full = _fs_full(a, rel) if a and not (kind == "kid" and _touches_drives(rel, None)) else None
    if not full or os.path.islink(full) or not os.path.isfile(full) or os.path.splitext(full)[1].lower() not in PIC_EXT \
            or os.path.getsize(full) > 6 * 1024 * 1024:
        return {"ok": False}
    with open(full, "rb") as f:
        return {"ok": True, "b64": base64.b64encode(f.read()).decode(), "ext": os.path.splitext(full)[1].lower()}


def acct_kill(kind, ident):
    """Close everything the person has open (time is up, or they signed out). ident 'all' = every account of that kind."""
    if kind not in KINDS:
        return {"ok": False}
    if ident == "all":
        users = [u.pw_name for u in pwd.getpwall() if u.pw_name == "guest" or u.pw_name.startswith(kind + "-")]
        users = [u for u in users if (u == "guest") == (kind == "guest")]
    else:
        a = _acct(kind, ident)
        if not a:
            return {"ok": False}
        users = [a[0]]
    for u in users:
        _sh(["pkill", "-u", u])
    return {"ok": True, "closed": users}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _reply(self, status, obj):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if not secrets.compare_digest(self.headers.get("X-Blank-Token", ""), TOKEN):
            return self._reply(403, {"error": "forbidden"})
        if self.headers.get("Origin"):          # browsers send Origin; the brain does not
            return self._reply(403, {"error": "forbidden"})
        try:
            n = int(self.headers.get("Content-Length", 0))
            data = json.loads(self.rfile.read(n) or b"{}")
        except Exception:  # noqa: BLE001
            return self._reply(400, {"error": "bad request"})
        if self.path == "/run":
            cmd = str(data.get("cmd", "")).strip()
            if not cmd:
                return self._reply(400, {"error": "no command"})
            timeout = max(5, min(int(data.get("timeout", 120)), 1800))
            return self._reply(200, run(cmd, timeout))
        if self.path == "/acct_user":
            return self._reply(200, acct_user(str(data.get("kind", "")), str(data.get("id", "")), str(data.get("action", ""))))
        if self.path == "/acct_run":
            return self._reply(200, acct_run(str(data.get("kind", "")), str(data.get("id", "")), data.get("argv")))
        if self.path == "/acct_share":
            return self._reply(200, acct_share(str(data.get("fk", "")), str(data.get("fi", "")), str(data.get("tk", "")),
                                               str(data.get("ti", "")), str(data.get("name", "")), data.get("path"),
                                               str(data.get("latest", "")), str(data.get("sender", ""))))
        if self.path == "/acct_pics":
            return self._reply(200, acct_pics(str(data.get("kind", "")), str(data.get("id", ""))))
        if self.path == "/acct_pic":
            return self._reply(200, acct_pic(str(data.get("kind", "")), str(data.get("id", "")), str(data.get("rel", ""))))
        if self.path == "/acct_fs":
            return self._reply(200, acct_fs(str(data.get("kind", "")), str(data.get("id", "")), str(data.get("op", "")),
                                            data.get("rel", ""), data.get("name", ""), data.get("extra")))
        if self.path == "/acct_fsfile":
            return self._reply(200, acct_fsfile(str(data.get("kind", "")), str(data.get("id", "")), str(data.get("rel", ""))))
        if self.path == "/acct_kill":
            return self._reply(200, acct_kill(str(data.get("kind", "")), str(data.get("id", ""))))
        if self.path == "/persist":
            return self._reply(200, run("/usr/local/sbin/blank-persist", 180))
        if self.path == "/power":
            what = str(data.get("what", ""))
            cmd = {"restart": "systemctl reboot",
                   "shutdown": "systemctl poweroff",
                   "restart-brain": "systemctl restart blank-brain blank-session"}.get(what)
            if what == "windows":
                # Dual-boot: start Windows ONCE on the next restart, straight from the laptop's own start-up menu
                # (never through Blank's loader, so Windows' BitLocker sees its normal start-up path).
                ent = ""
                try:
                    for ln in open("/etc/blank-dualboot"):
                        if ln.startswith("WINDOWS_ENTRY="):
                            ent = ln.split("=", 1)[1].strip()
                except OSError:
                    pass
                if not re.fullmatch(r"[0-9A-Fa-f]{4}", ent):
                    out = subprocess.run(["efibootmgr"], capture_output=True, text=True, timeout=10).stdout
                    m = re.search(r"^Boot([0-9A-Fa-f]{4})\*?\s+Windows Boot Manager", out, re.M)
                    ent = m.group(1) if m else ""
                if not ent:
                    return self._reply(200, {"ok": False, "error": "no windows"})
                cmd = f"efibootmgr -q -n {ent} && systemctl reboot"
            if not cmd:
                return self._reply(400, {"error": "unknown power action"})
            log("POWER " + what)
            # Reply first, then act after a short delay, so the screen gets the acknowledgement.
            import threading
            threading.Timer(1.5, lambda: run(cmd, 30)).start()
            return self._reply(200, {"ok": True})
        return self._reply(404, {"error": "not found"})


if __name__ == "__main__":
    write_token()
    ThreadingHTTPServer(("127.0.0.1", 8091), Handler).serve_forever()
