"""Editör ile önizleme aynı yerde mi çiziyor: harf harf karşılaştırma.

test/layout_parity_dump_test.dart her belgenin harflerinin editörde ve
önizlemenin PDF'inde nerede çizildiğini bir klasöre JSON olarak yazar; bu
betik onları karşılaştırır ve kaç belgede satırın başka yerde kırıldığını,
harfin başka sayfaya düştüğünü, satırın yatayda ya da dikeyde kaydığını
söyler. Gerçek belgeler makinede kalır.

    find ~/Belgeler -iname '*.udf' > /tmp/liste.txt
    mkdir /tmp/olcum
    FOLIO_PARITY_LIST=/tmp/liste.txt FOLIO_PARITY_OUT=/tmp/olcum \
        flutter test test/layout_parity_dump_test.dart
    python3 tool/layout_parity.py /tmp/olcum          # açılan belge
    python3 tool/layout_parity.py /tmp/olcum pdfEdited  # düzenlenen belge

Bir satır, editörde bir imleç yüksekliğindeki harflerdir; önizlemede bir
taban çizgisindekiler (aşağı sarkan harfler ve noktalama sayılmaz).
"""
import difflib
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

DESC = set("gjpqyçşğ,;()[]{}/|@$Q_")


def cluster(ed):
    """One top per editor row: a run in another size starts a hair lower."""
    by = defaultdict(set)
    for c in ed:
        by[(c[5], c[1])].add(c[3])
    rep = {}
    for k, tops in by.items():
        cur = None
        for t in sorted(tops):
            if cur is None or t - cur > 3:
                cur = t
            rep[(k, t)] = cur
    return [[c[0], c[1], c[2], rep[((c[5], c[1]), c[3])], c[4], c[5]] for c in ed]


def analyse(d, which="pdf"):
    pdf, ed = d[which], cluster(d["editor"])
    a = [c[0] for c in pdf]
    b = [c[0] for c in ed]
    pairs = []
    if a == b:
        pairs = list(zip(pdf, ed))
    else:
        sm = difflib.SequenceMatcher(None, a, b, autojunk=len(a) > 20000)
        for blk in sm.get_matching_blocks():
            for k in range(blk.size):
                pairs.append((pdf[blk.a + k], ed[blk.b + k]))
    matched = len(pairs)
    res = {
        "chars": len(ed), "pdfchars": len(pdf), "matched": matched,
        "pages": (d["pdfPages" if which == "pdf" else "pdfEditedPages"], d["editorPages"]),
    }
    if not pairs:
        return res
    # Page of each letter.
    res["page_off"] = sum(1 for p, e in pairs if p[1] != e[1])
    # Rows: an editor row is (editor, page, top).
    rows = defaultdict(list)
    for p, e in pairs:
        rows[(e[5], e[1], e[3])].append((p, e))
    # Line breaks: consecutive letters of one editor row on different PDF rows.
    breaks = 0
    bad_rows = []
    for key, items in rows.items():
        items.sort(key=lambda pe: pe[1][2])
        ys = [pe[0][4] for pe in items if pe[0][0] not in DESC and pe[0][0].isalnum()]
        pages = {pe[0][1] for pe in items}
        spread = (max(ys) - min(ys)) if ys else 0
        if spread > 4 or len(pages) > 1:
            breaks += 1
            bad_rows.append(key)
    res["rows"] = len(rows)
    res["row_split"] = breaks
    # PDF rows split across editor rows (the editor broke where the PDF did not).
    prow = defaultdict(set)
    for p, e in pairs:
        prow[(p[1], round(p[4]))].add((e[5], e[1], e[3]))
    # Same PDF baseline can be shared by table cells; count only same-editor.
    merged = 0
    for k, s in prow.items():
        by_ed = Counter(x[0] for x in s)
        if any(v > 1 for v in by_ed.values()):
            merged += 1
    res["row_merge"] = merged
    # Vertical: per editor row, PDF baseline minus editor top.
    offs = {}
    for key, items in rows.items():
        if key in bad_rows:
            continue
        ys = [pe[0][4] for pe in items if pe[0][0] not in DESC and pe[0][0].isalnum()]
        if ys:
            offs[key] = statistics.median(ys) - key[2]
    # Drift inside a page: each row against the page's first row of the
    # same height (a row's baseline sits lower in a taller row).
    heights = {}
    for key, items in rows.items():
        heights[key] = round(max(pe[1][4] - pe[1][3] for pe in items))
    drift = []
    per_page = defaultdict(list)
    for key, o in offs.items():
        if key[0] == 0:
            per_page[(key[1], heights[key])].append((key[2], o))
    for _, lst in per_page.items():
        lst.sort()
        base = lst[0][1]
        for top, o in lst:
            drift.append(o - base)
    res["drift_max"] = max((abs(x) for x in drift), default=0)
    res["drift_rows_3pt"] = sum(1 for x in drift if abs(x) > 3)
    # Horizontal: first letter of each editor row.
    dx = []
    for key, items in rows.items():
        if key in bad_rows:
            continue
        items.sort(key=lambda pe: pe[1][2])
        p, e = items[0]
        dx.append(p[2] - e[2])
    res["x_rows_2pt"] = sum(1 for x in dx if abs(x) > 2)
    de = []
    for key, items in rows.items():
        if key in bad_rows:
            continue
        p, e = max(items, key=lambda pe: pe[1][2])
        de.append(p[2] - e[2])
    res["xend_rows_2pt"] = sum(1 for x in de if abs(x) > 2)
    res["x_med"] = statistics.median(dx) if dx else 0
    return res


def main():
    out = Path(sys.argv[1])
    which = sys.argv[2] if len(sys.argv) > 2 else "pdf"
    results = []
    for f in sorted(out.glob("*.json")):
        d = json.loads(f.read_text())
        if "error" in d:
            results.append({"file": f.name, "error": d["error"]})
            continue
        r = analyse(d, which)
        r["file"] = f.name
        r["tables"] = d.get("tables", 0)
        results.append(r)
    Path(out.parent / f"results-{which}.json").write_text(json.dumps(results, indent=0))
    ok = [r for r in results if "error" not in r]
    n = len(ok)
    print(f"belgeler: {len(results)}, okunan: {n}, hata: {len(results) - n}")
    def share(pred):
        k = sum(1 for r in ok if pred(r))
        return f"{k} ({100 * k / max(n, 1):.0f}%)"
    print("sayfa sayısı farklı:", share(lambda r: r["pages"][0] != r["pages"][1]))
    print("harf eşleşmesi <%98:", share(lambda r: r["matched"] < 0.98 * max(r["chars"], r["pdfchars"])))
    print("en az 1 harf başka sayfada:", share(lambda r: r.get("page_off", 0) > 0))
    print("satır kırılımı farklı (editör satırı PDF'te bölünmüş):", share(lambda r: r.get("row_split", 0) > 0))
    print("satır kırılımı farklı (PDF satırı editörde bölünmüş):", share(lambda r: r.get("row_merge", 0) > 0))
    print("dikey kayma >3pt (sayfa içinde):", share(lambda r: r.get("drift_rows_3pt", 0) > 0))
    print("satır başı yatay fark >2pt:", share(lambda r: r.get("x_rows_2pt", 0) > 0))
    print("satır sonu yatay fark >2pt:", share(lambda r: r.get("xend_rows_2pt", 0) > 0))
    print("hiç fark yok:", share(lambda r: r["pages"][0] == r["pages"][1] and r.get("page_off", 0) == 0
                                 and r.get("row_split", 0) == 0 and r.get("row_merge", 0) == 0
                                 and r.get("drift_rows_3pt", 0) == 0 and r.get("x_rows_2pt", 0) == 0
                                 and r.get("xend_rows_2pt", 0) == 0))
    tot_rows = sum(r.get("rows", 0) for r in ok)
    print(f"satırlar: {tot_rows}, bölünen: {sum(r.get('row_split',0) for r in ok)}, "
          f"birleşen: {sum(r.get('row_merge',0) for r in ok)}, x>2pt: {sum(r.get('x_rows_2pt',0) for r in ok)}, "
          f"dikey>3pt: {sum(r.get('drift_rows_3pt',0) for r in ok)}, "
          f"son x>2pt: {sum(r.get('xend_rows_2pt',0) for r in ok)}")
    print("x medyanı dağılımı:", Counter(round(r.get("x_med", 0)) for r in ok).most_common(6))


if __name__ == "__main__":
    main()
