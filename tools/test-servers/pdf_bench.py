#!/usr/bin/env python3
"""Times every way a PDF reaches the reader, on the local test servers.

Copies a folder of PDFs into a "PDF Bench" library on the test Kavita (and
Komga, when its login is given), scans, runs PDFLoadBenchmarkTests
(Packages/MangaCore), writes the results table, then removes the library and
the copies again. The PDFs stay on this Mac: never commit them, and don't put
commercial titles from the results in the repo.

    KAVITA_KEY=... [KOMGA_USER=... KOMGA_PASSWORD=...] \\
    python3 tools/test-servers/pdf_bench.py ~/pdfs-to-time --out ~/pdf-bench.md

Options: --limit N (PDFs per server, default 12), --keep (leave the library),
--test-servers DIR (default $TEST_SERVERS_DIR or
~/Developer/Agentic/_threads/test-servers).
"""
import argparse, base64, json, os, shutil, subprocess, sys, time, urllib.parse, urllib.request
from pathlib import Path

LIB = "PDF Bench"
KAVITA = os.environ.get("KAVITA_URL", "http://localhost:5005")
KOMGA = os.environ.get("KOMGA_URL", "http://localhost:25600")


def call(method, url, body=None, headers=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers={"Content-Type": "application/json",
                                                                         "Accept": "application/json", **(headers or {})})
    with urllib.request.urlopen(req, timeout=120) as r:
        raw = r.read()
    return json.loads(raw) if raw.strip().startswith((b"{", b"[")) else raw


def kavita_setup(key, root):
    q = urllib.parse.urlencode({"apiKey": key, "pluginName": "pdf-bench"})
    jwt = call("POST", f"{KAVITA}/api/Plugin/authenticate?{q}")["token"]
    h = {"Authorization": f"Bearer {jwt}"}
    libs = call("GET", f"{KAVITA}/api/Library/libraries", headers=h)
    lib = next((l for l in libs if l["name"] == LIB), None)
    if not lib:
        call("POST", f"{KAVITA}/api/Library/create", {"name": LIB, "type": 2, "folders": [str(root)],
             "fileGroupTypes": [1, 2, 3, 4], "excludePatterns": [], "metadataProvider": 3}, h)
        lib = next(l for l in call("GET", f"{KAVITA}/api/Library/libraries", headers=h) if l["name"] == LIB)
    call("POST", f"{KAVITA}/api/Library/scan?libraryId={lib['id']}&force=true", headers=h)
    return h, lib["id"]


def kavita_wait(h, lib_id, expected):
    for _ in range(240):
        body = {"statements": [{"comparison": 0, "field": 19, "value": str(lib_id)}], "combination": 1,
                "limitTo": 0, "sortOptions": {"sortField": 1, "isAscending": True}}
        series = call("POST", f"{KAVITA}/api/Series/all-v2?PageNumber=1&PageSize=500", body, h)
        if len(series) >= expected:
            return
        time.sleep(2)
    sys.exit(f"Kavita found fewer than {expected} PDFs after 8 minutes")


def kavita_remove(h, lib_id):
    call("DELETE", f"{KAVITA}/api/Library/delete?libraryId={lib_id}", headers=h)


def komga_setup(user, password, root):
    auth = base64.b64encode(f"{user}:{password}".encode()).decode()
    h = {"Authorization": f"Basic {auth}"}
    lib = next((l for l in call("GET", f"{KOMGA}/api/v1/libraries", headers=h) if l["name"] == LIB), None)
    if not lib:
        lib = call("POST", f"{KOMGA}/api/v1/libraries", {"name": LIB, "root": str(root)}, h)
    call("POST", f"{KOMGA}/api/v1/libraries/{lib['id']}/scan", headers=h)
    return h, lib["id"]


def komga_wait(h, lib_id, expected):
    for _ in range(240):
        page = call("GET", f"{KOMGA}/api/v1/books?library_id={lib_id}&media_status=READY&size=1", headers=h)
        if page.get("totalElements", 0) >= expected:
            return
        time.sleep(2)
    sys.exit(f"Komga analysed fewer than {expected} PDFs after 8 minutes")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pdfs", type=Path)
    ap.add_argument("--out", type=Path, default=Path("pdf-bench.md"))
    ap.add_argument("--limit", type=int, default=12)
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--test-servers", type=Path,
                    default=Path(os.environ.get("TEST_SERVERS_DIR", "~/Developer/Agentic/_threads/test-servers")).expanduser())
    a = ap.parse_args()
    pdfs = sorted(p for p in a.pdfs.iterdir() if p.suffix.lower() == ".pdf")
    if not pdfs:
        sys.exit("no PDFs in " + str(a.pdfs))
    root = a.test_servers / "content" / "PDFBench"
    for p in pdfs:  # one folder per book (Kavita ignores files in a library root)
        d = root / p.stem
        d.mkdir(parents=True, exist_ok=True)
        if not (d / p.name).exists():
            os.link(p, d / p.name) if p.stat().st_dev == d.stat().st_dev else shutil.copy2(p, d / p.name)
    env = dict(os.environ, PDF_BENCH_LIBRARY=LIB, PDF_BENCH_OUT=str(a.out.resolve()), PDF_BENCH_LIMIT=str(a.limit))
    cleanups = []
    try:
        if os.environ.get("KAVITA_KEY"):
            h, lid = kavita_setup(os.environ["KAVITA_KEY"], root)
            cleanups.append(lambda: kavita_remove(h, lid))
            kavita_wait(h, lid, len(pdfs))
            env.update(PDF_BENCH_KAVITA_URL=KAVITA, PDF_BENCH_KAVITA_KEY=os.environ["KAVITA_KEY"])
        if os.environ.get("KOMGA_USER"):
            kh, kid = komga_setup(os.environ["KOMGA_USER"], os.environ.get("KOMGA_PASSWORD", ""), root)
            cleanups.append(lambda: call("DELETE", f"{KOMGA}/api/v1/libraries/{kid}", headers=kh))
            komga_wait(kh, kid, len(pdfs))
            env.update(PDF_BENCH_KOMGA_URL=KOMGA, PDF_BENCH_KOMGA_USER=os.environ["KOMGA_USER"],
                       PDF_BENCH_KOMGA_PASSWORD=os.environ.get("KOMGA_PASSWORD", ""))
        pkg = Path(__file__).resolve().parents[2] / "Packages" / "MangaCore"
        r = subprocess.run(["swift", "test", "--filter", "PDFLoadBenchmarkTests"], cwd=pkg, env=env)
        print(a.out.read_text() if a.out.exists() else "no results written")
        sys.exit(r.returncode)
    finally:
        if not a.keep:
            for c in cleanups:
                try:
                    c()
                except Exception as e:  # leave the rest of the cleanup running
                    print("cleanup:", e)
            shutil.rmtree(root, ignore_errors=True)


if __name__ == "__main__":
    main()
