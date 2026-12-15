"""Best-shot picker: finds bursts / several clicks of the same moment and keeps only the best 1-2.

Modes:
  scan   - index photos (resumable, runs in batches), group similar shots, write plan + report.html. Moves nothing.
  apply  - move the rejected shots from the plan into the _similar_rejects folder (nothing is deleted).
  undo   - move every file from the last apply back to where it was.

Paths come from env vars set by PhotoSorter.bat:
  HDD=/hdd  PHOTOS_REL=Photos  WORK_REL=immich-hdd/bestshot-data  KEEP=1
"""
import os, sys, json, csv, time, sqlite3, html, shutil
from datetime import datetime
from multiprocessing import Pool

import numpy as np
from PIL import Image, ImageOps
try:
    import pillow_heif
    pillow_heif.register_heif_opener()
except Exception:
    pass

HDD = os.environ.get("HDD", "/hdd")
PHOTOS = os.path.join(HDD, os.environ.get("PHOTOS_REL", "").strip("/\\ "))
WORK = os.path.join(HDD, os.environ.get("WORK_REL", "bestshot-data").strip("/\\ "))
REJECTS = os.path.join(WORK, "_similar_rejects")
APP_DIR = os.path.dirname(WORK)
KEEP = int(os.environ.get("KEEP", "1")) if os.environ.get("KEEP", "1").strip() in ("1", "2", "3") else 1
MAX_GAP = float(os.environ.get("MAX_GAP_SECONDS", "30"))   # clicks further apart than this are never grouped
MAX_HASH = int(os.environ.get("MAX_HASH_DISTANCE", "10"))  # 0-64; lower = stricter "looks the same"
EXTS = {".jpg", ".jpeg", ".png", ".heic", ".heif", ".webp", ".tif", ".tiff"}


def exif_time(img):
    try:
        ex = img.getexif()
        v = ex.get_ifd(0x8769).get(36867) or ex.get(306)
        if v:
            return datetime.strptime(str(v).strip()[:19], "%Y:%m:%d %H:%M:%S").timestamp()
    except Exception:
        pass
    return None


def analyse(args):
    path, mtime, size = args
    try:
        with Image.open(path) as img:
            ts = exif_time(img) or mtime
            w, h = img.size
            try:
                img.draft("L", (1000, 1000))  # fast JPEG decode at reduced size
            except Exception:
                pass
            img = ImageOps.exif_transpose(img).convert("L")
            img.thumbnail((800, 800))
            a = np.asarray(img, dtype=np.float32)
            # dHash 64-bit
            small = np.asarray(img.resize((9, 8), Image.BILINEAR), dtype=np.int16)
            bits = (small[:, 1:] > small[:, :-1]).flatten()
            dh = int("".join("1" if b else "0" for b in bits), 2)
            # sharpness: variance of Laplacian, whole frame and centre (subject is usually central)
            lap = (4 * a[1:-1, 1:-1] - a[:-2, 1:-1] - a[2:, 1:-1] - a[1:-1, :-2] - a[1:-1, 2:])
            hh, ww = lap.shape
            centre = lap[hh // 4: 3 * hh // 4, ww // 4: 3 * ww // 4]
            sharp = 0.4 * float(lap.var()) + 0.6 * float(centre.var())
            # exposure: penalise very dark / blown-out frames
            mean = float(a.mean())
            expo = 1.0 - min(abs(mean - 120.0) / 160.0, 0.6)
            return (path, mtime, size, ts, w * h, dh, sharp * expo, None)
    except Exception as e:
        return (path, mtime, size, None, None, None, None, str(e)[:200])


def db():
    os.makedirs(WORK, exist_ok=True)
    c = sqlite3.connect(os.path.join(WORK, "index.db"))
    c.execute("create table if not exists f(path text primary key, mtime real, size int, ts real, px int, dh text, score real, err text)")
    return c


def list_photos():
    found = []
    for root, dirs, files in os.walk(PHOTOS):
        dirs[:] = sorted(d for d in dirs if not d.startswith((".", "_similar_rejects", "@eaDir", "$RECYCLE", "System Volume"))
                         and os.path.join(root, d) != APP_DIR)
        for n in sorted(files):
            if os.path.splitext(n)[1].lower() in EXTS and not n.startswith("."):
                found.append(os.path.join(root, n))
                if len(found) % 5000 == 0:
                    print(f"  {len(found)} photos listed so far...", flush=True)
    return found


def photos_from_windows_list():
    """Photo Sorter makes photo-list-win.txt on the Windows side (much faster than listing through Docker).
    Turn its Windows paths (E:\\Photos\\a.jpg) into paths inside this container (/hdd/Photos/a.jpg)."""
    win = os.path.join(WORK, "photo-list-win.txt")
    if not os.path.exists(win):
        return None
    out = []
    with open(win, encoding="utf-8-sig", errors="replace") as f:
        for line in f:
            line = line.strip()
            if len(line) < 3 or line[1] != ":":
                continue
            p = HDD + line[2:].replace("\\", "/")
            name = os.path.basename(p)
            if os.path.splitext(name)[1].lower() not in EXTS or name.startswith("."):
                continue
            if p.startswith(APP_DIR + "/") or "/_similar_rejects/" in p or "/$RECYCLE" in p:
                continue
            out.append(p)
    out.sort(key=lambda p: (os.path.dirname(p), os.path.basename(p)))
    os.remove(win)
    return out


def all_photos():
    lst = photos_from_windows_list()
    if lst is None:
        print("Listing photos through Docker (slow for big folders)...", flush=True)
        lst = list_photos()
    return lst


def batch():
    """Look at the next BATCH photos only (default 100), so results come in minutes."""
    if not os.path.isdir(PHOTOS):
        sys.exit(f"Photos folder not found: {PHOTOS}")
    size = int(os.environ.get("BATCH", "100") or 100)
    c = db()
    lst_file, pos_file = os.path.join(WORK, "photo-list.txt"), os.path.join(WORK, "batch-position.txt")
    if not os.path.exists(lst_file):
        with open(lst_file + ".tmp", "w", encoding="utf-8") as f:
            f.write("\n".join(all_photos()))
        os.replace(lst_file + ".tmp", lst_file)
        with open(pos_file, "w") as f:
            f.write("0")
    allp = [l for l in open(lst_file, encoding="utf-8").read().split("\n") if l]
    pos = int(open(pos_file).read().strip() or 0) if os.path.exists(pos_file) else 0
    if pos >= len(allp):
        print("All batches are done. Choose 'Start over' to check everything again (for example after adding photos).")
        return
    start = pos
    end = min(pos + size, len(allp))
    def cached_or_new(p):
        try:
            st = os.stat(p)
        except OSError as e:
            return (p, 0, 0, None, None, None, None, str(e))
        r = c.execute("select path, mtime, size, ts, px, dh, score, err from f where path=?", (p,)).fetchone()
        if r and r[1] == st.st_mtime and r[2] == st.st_size and r[5]:
            return r[:5] + (int(r[5], 16),) + r[6:]
        return analyse((p, st.st_mtime, st.st_size))
    analyse_path = cached_or_new
    print(f"Checking photos {start + 1}-{end} of {len(allp)}...", flush=True)
    rows = []
    for i, p in enumerate(allp[start:end], 1):
        rows.append(analyse_path(p))
        if i % 5 == 0 or i == end - start:
            print(f"PROGRESS {i}/{end - start}", flush=True)
    # don't cut a burst in half: keep taking photos while they belong to the last one's group
    while end < len(allp) and os.path.dirname(allp[end]) == os.path.dirname(allp[end - 1]):
        r = analyse_path(allp[end])
        last = rows[-1]
        if r[3] is None or last[3] is None or not (abs(r[3] - last[3]) <= MAX_GAP and
                bin(r[5] ^ last[5]).count("1") <= MAX_HASH):
            break
        rows.append(r)
        end += 1
    for p, m, s_, ts, px, dh, sc, err in rows:
        c.execute("insert or replace into f values(?,?,?,?,?,?,?,?)",
                  (p, m, s_, ts, px, None if dh is None else format(dh, "016x"), sc, err))
    c.commit()
    with open(pos_file, "w") as f:
        f.write(str(end))
    plan = group(c, paths=set(allp[start:end]))
    write_outputs(plan, title=f"Batch: photos {start + 1}-{end} of {len(allp)}")


def analyse_path(p):
    try:
        st = os.stat(p)
        return analyse((p, st.st_mtime, st.st_size))
    except OSError as e:
        return (p, 0, 0, None, None, None, None, str(e))


def restart():
    for n in ("photo-list.txt", "batch-position.txt", "plan.json"):
        try:
            os.remove(os.path.join(WORK, n))
        except OSError:
            pass
    print("Batches reset. The next batch re-reads the photo list and starts from the first photo.")


def scan():
    if not os.path.isdir(PHOTOS):
        sys.exit(f"Photos folder not found: {PHOTOS}")
    c = db()
    known = {p: (m, s) for p, m, s in c.execute("select path, mtime, size from f")}
    todo, seen = [], set()
    print(f"Looking through {PHOTOS} ...", flush=True)
    for p in all_photos():
        try:
            st = os.stat(p)
        except OSError:
            continue
        seen.add(p)
        if known.get(p) != (st.st_mtime, st.st_size):
            todo.append((p, st.st_mtime, st.st_size))
    gone = [p for p in known if p not in seen]
    c.executemany("delete from f where path=?", [(p,) for p in gone])
    c.commit()
    print(f"{len(seen)} photos found, {len(todo)} new or changed to analyse (already done ones are skipped).", flush=True)
    t0, done = time.time(), 0
    with Pool(max(1, (os.cpu_count() or 2) - 1)) as pool:
        for r in pool.imap_unordered(analyse, todo, chunksize=16):
            p, m, s, ts, px, dh, sc, err = r
            c.execute("insert or replace into f values(?,?,?,?,?,?,?,?)",
                      (p, m, s, ts, px, None if dh is None else format(dh, "016x"), sc, err))
            done += 1
            if done % 500 == 0:
                c.commit()
                rate = done / max(time.time() - t0, 1)
                print(f"  {done}/{len(todo)} analysed, about {int((len(todo) - done) / rate / 60)} min left", flush=True)
            if done % 20 == 0:
                print(f"PROGRESS {done}/{len(todo)}", flush=True)
    c.commit()
    plan = group(c)
    write_outputs(plan)


def group(c, paths=None):
    rows = c.execute("select path, ts, px, dh, score from f where err is null and dh is not null").fetchall()
    if paths is not None:
        rows = [r for r in rows if r[0] in paths]
    by_dir = {}
    if not rows:
        return []
    for r in rows:
        by_dir.setdefault(os.path.dirname(r[0]), []).append(r)
    groups = []
    for d, items in by_dir.items():
        items.sort(key=lambda r: (r[1], r[0]))
        cur = [items[0]]
        for prev, r in zip(items, items[1:]):
            close_in_time = (r[1] - prev[1]) <= MAX_GAP
            looks_same = bin(int(r[3], 16) ^ int(prev[3], 16)).count("1") <= MAX_HASH
            if close_in_time and looks_same:
                cur.append(r)
            else:
                if len(cur) > 1:
                    groups.append(cur)
                cur = [r]
        if len(cur) > 1:
            groups.append(cur)
    plan = []
    for g in groups:
        maxpx = max(r[2] for r in g)
        # never let a small resized copy beat the full-size original, then pick the sharpest
        ranked = sorted(g, key=lambda r: (r[2] >= 0.9 * maxpx, r[4]), reverse=True)
        plan.append({"keep": [r[0] for r in ranked[:KEEP]], "reject": [r[0] for r in ranked[KEEP:]],
                     "scores": {r[0]: round(r[4], 1) for r in g}})
    return plan


def write_outputs(plan, title="All photos"):
    with open(os.path.join(WORK, "plan.json"), "w") as f:
        json.dump({"keep_per_group": KEEP, "groups": plan}, f)
    nrej = sum(len(g["reject"]) for g in plan)
    rep = os.path.join(WORK, "report.html")
    rel = lambda p: html.escape(os.path.relpath(p, WORK).replace(os.sep, "/"))
    with open(rep, "w", encoding="utf-8") as f:
        f.write("<!doctype html><meta charset=utf-8><title>Best shot report</title><style>"
                "body{font-family:sans-serif;margin:20px;background:#f6f6f6}.g{background:#fff;margin:12px 0;padding:10px;border-radius:8px}"
                "figure{display:inline-block;margin:4px;text-align:center;font-size:12px}img{height:160px;border:4px solid #ccc;border-radius:4px}"
                ".k img{border-color:#2a9d4b}.r img{border-color:#d33;opacity:.6}</style>")
        f.write(f"<h1>Best shot report</h1><h3>{html.escape(title)}</h3><p>{len(plan)} groups of similar clicks. Keeping {KEEP} per group "
                f"(green), moving {nrej} others (red) to the rejects folder when you choose Apply. Nothing has been moved yet.</p>")
        for i, g in enumerate(plan[:3000]):
            f.write(f"<div class=g><b>Group {i + 1}</b> &middot; {html.escape(os.path.dirname(g['keep'][0]))}<br>")
            for cls, lst in (("k", g["keep"]), ("r", g["reject"])):
                for p in lst:
                    f.write(f"<figure class={cls}><img loading=lazy src=\"{rel(p)}\"><figcaption>"
                            f"{'KEEP' if cls == 'k' else 'move'} &middot; {html.escape(os.path.basename(p))}<br>sharpness {g['scores'][p]}</figcaption></figure>")
            f.write("</div>")
        if len(plan) > 3000:
            f.write(f"<p>Showing the first 3000 of {len(plan)} groups.</p>")
    print(f"\n{title}")
    print(f"Done. {len(plan)} groups of similar clicks found; {nrej} extra shots would be moved.", flush=True)
    print(f"Nothing has been moved yet. Review: {rep}", flush=True)


def apply():
    pf = os.path.join(WORK, "plan.json")
    if not os.path.exists(pf):
        sys.exit("Run 'Find best shots' first.")
    plan = json.load(open(pf))["groups"]
    log = os.path.join(WORK, "moved.csv")
    n = 0
    with open(log, "a", newline="") as f:
        w = csv.writer(f)
        for g in plan:
            for p in g["reject"]:
                if not os.path.exists(p):
                    continue
                dst = os.path.join(REJECTS, os.path.relpath(p, HDD))
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                shutil.move(p, dst)
                w.writerow([p, dst])
                n += 1
                if n % 500 == 0:
                    f.flush()
                    print(f"  {n} moved", flush=True)
    os.remove(pf)
    print(f"Moved {n} extra shots to {REJECTS}. Check them, then delete that folder yourself, or use Undo.", flush=True)


def undo():
    log = os.path.join(WORK, "moved.csv")
    if not os.path.exists(log):
        sys.exit("Nothing to undo.")
    n = 0
    for src, dst in csv.reader(open(log)):
        if os.path.exists(dst) and not os.path.exists(src):
            os.makedirs(os.path.dirname(src), exist_ok=True)
            shutil.move(dst, src)
            n += 1
    os.rename(log, log + f".undone-{int(time.time())}")
    print(f"Put back {n} photos.", flush=True)


if __name__ == "__main__":
    {"scan": scan, "batch": batch, "restart": restart, "apply": apply, "undo": undo}[sys.argv[1] if len(sys.argv) > 1 else "scan"]()
