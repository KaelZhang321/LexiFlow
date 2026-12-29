#!/usr/bin/env python3
"""Build a larger English-Chinese Tatoeba sentence pair file from full exports."""
import bz2, json, sys, tarfile, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "Tools/etl/.cache/tatoeba_full"
BASE = "https://downloads.tatoeba.org/exports"
URLS = {
    "cmn_sentences.tsv.bz2": f"{BASE}/per_language/cmn/cmn_sentences.tsv.bz2",
    "eng_sentences.tsv.bz2": f"{BASE}/per_language/eng/eng_sentences.tsv.bz2",
    "links.tar.bz2": f"{BASE}/links.tar.bz2",
}

def ensure(name):
    target = CACHE / name
    if target.exists() and target.stat().st_size > 1000:
        return target
    part = target.with_suffix(target.suffix + ".part")
    print(f"[download] {name}", flush=True)
    req = urllib.request.Request(URLS[name], headers={"User-Agent": "LexiFlow-ETL/1.0"})
    with urllib.request.urlopen(req, timeout=300) as resp, part.open("wb") as out:
        while True:
            chunk = resp.read(1024 * 1024)
            if not chunk:
                break
            out.write(chunk)
    part.replace(target)
    return target

def main():
    start = time.time()
    cmn_path = ensure("cmn_sentences.tsv.bz2")
    eng_path = ensure("eng_sentences.tsv.bz2")
    links_path = ensure("links.tar.bz2")
    print(f"[loaded] downloads {time.time()-start:.1f}s", flush=True)

    cmn = {}
    with bz2.open(cmn_path, "rt", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 3:
                text = parts[2].strip()
                if text:
                    cmn[parts[0]] = text
    print(f"[cmn] {len(cmn)} sentences", flush=True)

    eng_to_zh = {}
    link_count = 0
    with tarfile.open(links_path, "r|bz2") as tf:
        for member in tf:
            if not member.isfile():
                continue
            name = member.name.lower()
            if "links" not in name:
                continue
            fh = tf.extractfile(member)
            if fh is None:
                continue
            for raw in fh:
                parts = raw.decode("utf-8", errors="replace").rstrip("\r\n").split("\t")
                if len(parts) < 2:
                    continue
                a, b = parts[0], parts[1]
                link_count += 1
                if a in cmn and b not in cmn:
                    eng_to_zh[b] = cmn[a]
                elif b in cmn and a not in cmn:
                    eng_to_zh[a] = cmn[b]
            break
    print(f"[links] {link_count} rows, {len(eng_to_zh)} candidate pairs, {time.time()-start:.1f}s", flush=True)

    out_path = CACHE / "cmn.txt"
    kept = 0
    seen = set()
    with bz2.open(eng_path, "rt", encoding="utf-8", errors="replace") as fh, out_path.open("w", encoding="utf-8") as out:
        for line in fh:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            sid, text = parts[0], parts[2].strip()
            zh = eng_to_zh.get(sid)
            if not zh or not text:
                continue
            if len(text) < 5 or len(text) > 220:
                continue
            key = text.lower()
            if key in seen:
                continue
            seen.add(key)
            out.write(f"{text}\t{zh}\tCC-BY 2.0 FR (Tatoeba #{sid})\n")
            kept += 1
    print(f"[done] kept={kept} out={out_path} size={out_path.stat().st_size/1024/1024:.2f}MB time={time.time()-start:.1f}s", flush=True)

if __name__ == "__main__":
    main()
