#!/usr/bin/env python3
"""Banaozel'in hukuk rehberini Folio'ya aktarır: assets/mevzuat/rehber.json.

Banaozel'de (avukatos/banaozel/server) rehberin tek kaynağı her konunun
`rehber_kaynak/<dizin>/REHBER.md` dosyasıdır; konu listesi, araç açıklamasındaki
özet (KONULAR_OZET) ve takma adlar (`rehber_getir` içindeki `esle`) da
`katip_rehber.py`'dedir. Bu betik onları okur, Banaozel'in araç adlarını
Folio'nun araçlarına çevirir, Banaozel'e özgü kaynak notlarını çıkarır ve
Folio'nun kendi konusunu ("sure") ve kendi takma adlarını korur. Kararların
yanındaki "canli:…" kimlikleri kalır: Folio'nun karar_getir'i onları açar.

Kullanım:
    python3 tool/mevzuat/rehber_aktar.py ~/Projeler/avukatos/banaozel/server

Çevrilemeyen bir araç adı kalırsa yazmaz, hangi konuda kaldığını söyler.
"""
from __future__ import annotations

import ast
import json
import re
import sys
from pathlib import Path

HEDEF = Path(__file__).resolve().parents[2] / "assets" / "mevzuat" / "rehber.json"

#: Folio'nun kendi konuları: Banaozel'de yok, aktarımda korunur.
FOLIO_KONULARI = ("sure",)

#: Konu anahtarı → rehber_kaynak altındaki dizin (çoğu anahtarın alt çizgili hâli).
DIZIN_ISTISNA = {"el-atma": "el_atma_kamulastirma"}

#: Cümle düzeyinde çeviriler: aracın Folio'da karşılığı yoksa ya da çağrının
#: biçimi farklıysa cümle Folio'ya göre yazılır. Sıra önemli (önce uzunlar).
CUMLE = [
    # Dilekçe: Folio'da metin taslak_oner ile avukata sunulur.
    (re.compile(r"sen METNİ dilekce_yaz aracına ver;\s*\nsonradan düzeltmeyi dilekce_duzelt ile "
                r"yalnız değişen parçayla yap, metni yeniden ya[^\n)]*"),
     "sen METNİ taslak_oner aracına ver;\ndüzeltmede metnin tamamını değil yalnız değişen parçayı ver."),
    # Sözleşme: Folio'da tercih aracı yok; tercihler avukata sorulur.
    (re.compile(r"Katmanlı tercihleri ayırmak somut işe katkı sağlıyorsa `?sozlesme_playbook`?\s*\n?"
                r"aracını istek bağlamındaki bilgilerle çağırabili[^\n]*"),
     "Katmanlı tercihleri ayırmak somut işe katkı sağlıyorsa avukata müvekkilin\ntercihlerini sor;"),
    # Atıf: künye Folio'nun karar araçlarından.
    (re.compile(r"\(arsiv_ara/tam_metin, canli_ara/canli_metin, yargi araçları\)"),
     "(karar_ara ve karar_getir)"),
    (re.compile(r" \(yargi aracı search_sigorta_tahkim_decisions\)"), ""),
    (re.compile(r"yargi araçları \(search_\.\.\.\) / \w+"), "karar_ara"),
    (re.compile(r"\bAvukatOS\b"), "Folio"),
    # AYM: Folio'nun karar_ara'sı Anayasa Mahkemesi kararlarını da arar.
    (re.compile(r"`aym_karar\(basvuru_no=\"([^\"]+)\"\)`"), r'`karar_ara("\1")`'),
    (re.compile(r"`?(?:mcp__yargi__)?search_anayasa_unified`?"), "`karar_ara`"),
    (re.compile(r"`?get_anayasa_document_unified`?"), "`karar_getir`"),
    (re.compile(r"`?search_uyusmazlik_decisions`?"), '`kurul_karar_ara` (kurum "uyusmazlik")'),
    # Malpraktis: Banaozel'in derlemesi Folio'da yok; kararlar karar_ara ile.
    (re.compile(r"`derleme_ara\(derleme=\"[^\"]+\"\)`"), "`karar_ara`"),
    (re.compile(r" — arşivde, `tam_metin\(\"\d+\"\)`"), ""),
    (re.compile(r"; üçten fazla adayı karşılaştıracaksan önce `karar_tara`\."), "."),
    # Banaozel'in kaynak kayıtları (KAYNAK.md) Folio'ya gelmez.
    (re.compile(r"; künyeler ve `canli:` kimlikleri KAYNAK\.md'de\."), "."),
    (re.compile(r" \(künyeler ve `canli:` kimlikleri KAYNAK\.md'de\)"), ""),
    (re.compile(r"\s*Künyeler KAYNAK\.md'de\."), ""),
    (re.compile(r"; künyeler KAYNAK\.md\)"), ")"),
    (re.compile(r" \(Claude \+ Codex[^)]*\)"), ""),
]

#: Araç adı çevirileri (Banaozel → Folio).
ARAC = {
    "mevzuat_getir": "mevzuat_madde",
    "canli_ara": "karar_ara",
    "arsiv_ara": "karar_ara",
    "derleme_ara": "karar_ara",
    "aym_karar": "karar_ara",
    "canli_metin": "karar_getir",
    "tam_metin": "karar_getir",
    "dava_bilgi": "dosya_bilgisi",
    "dava_evrak_ara": "dosya_evraklari",
    "dava_evrak_getir": "evrak_oku",
    "dilekce_yaz": "taslak_oner",
    "dilekce_duzelt": "taslak_oner",
    "tarih_baslangic": "tarih_bas",
}

#: Folio'da olmayan, çevrilmeden kalırsa aktarımı durduran adlar.
YASAK = re.compile(r"\b(" + "|".join(sorted(ARAC)) + r"|derleme|karar_tara|sozlesme_playbook|"
                   r"basvuru_no|search_\w*|get_[a-z_]+_unified|mcp__\w+|AvukatOS|yargi araçları)\b")


def cevir(metin: str) -> str:
    for desen, yerine in CUMLE:
        metin = desen.sub(yerine, metin)
    for eski, yeni in ARAC.items():
        metin = re.sub(rf"\b{eski}\b", yeni, metin)
    # Aynı araca çevrilen iki ad yan yana kalmasın: "karar_ara/karar_ara".
    for ad in set(ARAC.values()):
        metin = re.sub(rf"(`?){ad}\1(?:\s*(?:/|,|ve|ya da|veya)\s*`?{ad}`?)+", rf"\g<1>{ad}\g<1>", metin)
    return metin


def katip_rehber(server: Path) -> tuple[dict[str, str], str, dict[str, str]]:
    """(konu → dizin, KONULAR_OZET, takma adlar) — katip_rehber.py'den, çalıştırmadan."""
    agac = ast.parse((server / "katip_rehber.py").read_text(encoding="utf-8"))
    konular: dict[str, str] = {}
    ozet = ""
    takma: dict[str, str] = {}
    for dugum in ast.walk(agac):
        if not isinstance(dugum, ast.Assign) or not isinstance(dugum.targets[0], ast.Name):
            continue
        ad = dugum.targets[0].id
        if ad == "REHBER" and isinstance(dugum.value, ast.Dict):
            for k in dugum.value.keys:
                anahtar = ast.literal_eval(k)
                konular[anahtar] = DIZIN_ISTISNA.get(anahtar, anahtar.replace("-", "_"))
        elif ad == "KONULAR_OZET":
            ozet = ast.literal_eval(dugum.value)
        elif ad == "esle":
            takma = ast.literal_eval(dugum.value)
    if not konular or not ozet or not takma:
        sys.exit("katip_rehber.py'de REHBER, KONULAR_OZET ya da esle bulunamadı")
    return konular, ozet, takma


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    server = Path(sys.argv[1]).expanduser().resolve()
    konular, ozet, takma = katip_rehber(server)
    eski = json.loads(HEDEF.read_text(encoding="utf-8"))

    rehber: dict[str, str] = {}
    kalan: list[str] = []
    for anahtar, dizin in konular.items():
        yol = server / "rehber_kaynak" / dizin / "REHBER.md"
        metin = cevir(yol.read_text(encoding="utf-8"))
        for m in YASAK.finditer(metin):
            kalan.append(f"{anahtar}: {m.group(0)} …{metin[max(0, m.start() - 60):m.end() + 30]!r}")
        rehber[anahtar] = metin.rstrip() + "\n"
    if kalan:
        sys.exit("Çevrilmemiş araç adları:\n  " + "\n  ".join(kalan))

    # Folio'nun kendi konusu, özetteki satırı ve takma adları.
    for konu in FOLIO_KONULARI:
        rehber[konu] = eski["rehber"][konu]
        satir = re.search(rf"{konu} \([^()]*(?:\([^()]*\)[^()]*)*\), ", eski["konular"])
        if satir and satir.group(0) not in ozet:
            ozet = ozet.replace("DOMAIN — ", satir.group(0) + "DOMAIN — ", 1)
    birlesik = dict(takma)
    for k, v in eski["takma"].items():
        if v in rehber:
            birlesik.setdefault(k, v)

    takma_son = {k: v for k, v in birlesik.items() if v in rehber}
    ayni = (eski.get("rehber") == rehber and eski.get("takma") == takma_son
            and eski.get("konular") == cevir(ozet))
    yeni = {
        "surum": int(eski.get("surum", 1)) + (0 if ayni else 1),
        "kaynak": "Banaozel rehber_kaynak (tool/mevzuat/rehber_aktar.py)",
        "konular": cevir(ozet),
        "rehber": rehber,
        "takma": takma_son,
    }
    HEDEF.write_text(json.dumps(yeni, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"{HEDEF}: {len(rehber)} konu, {len(yeni['takma'])} takma ad, "
          f"{sum(len(v) for v in rehber.values())} karakter")


if __name__ == "__main__":
    main()
