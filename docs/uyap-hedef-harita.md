# UYAP hedef haritası (öneri, 14 Ekim 2026)

Bu belge **olması gerekeni** anlatır. Bugünkü durum: [uyap-senkron-haritasi.md](uyap-senkron-haritasi.md).
Kanal bilgileri `banaozel`in ölçümlü belgelerinden (`MobilUYAP.md`, `uyapweb.md`,
`output/celse-denetimi-2026-09-13/RAPOR.md`) ve Folio'nun kanal tablosundan
(`lib/services/portal/portal_channel.dart`) alındı. Onaylanınca kod bu belgeye göre değişir; belgede
olmayan hiçbir tetikleme kalmaz.

## 1. İki kanal neyi verir

| Bilgi | UYAP Web portalı | UYAP Mobil API |
|---|---|---|
| Portföy: mahkeme dosyaları (istinaf dahil) | ✅ birim türü başına liste, 500'lük sayfa, **toplam sayı verir** | ✅ birim → mahkeme → dosya, 100'lük sayfa; mahkeme şart |
| Portföy: **Yargıtay** | ✅ daire daire | ❌ **14 Ekim 2026 denendi**: `yargibirimleri/{3,4,5,7,8,9,10,14}` boş; Yargıtay birimi hiçbir kodda yok; uygulama paketinde Yargıtay yolu yok |
| Portföy: istinaf (BAM) daireleri | ✅ | ✅ zaten kapsamda: BAM ceza (7702) tür **0**'da, BAM hukuk (7703, 7710) tür **1**'de (14 Ekim 2026 ölçüldü) |
| Portföy: **Tazminat Komisyonu** | ❓ web hiç sormuyor (kodu bulunmalı) | ✅ **tür 26** (7100). 14 Ekim 2026: 1 dosya (2025/5984) — **portföyde yoktu, ne web getirmişti ne mobil soruyordu** |
| Portföy: satış memurluğu, arabuluculuk | ✅ (11, 13) | ✅ tür 11 (9791), tür 25 (6701, 6702); bu avukatta dosya yok |
| Tür 12 ve 13 (mobil) | — | **Sorulmaz**: 13, 1'in alt kümesi (Manavgat 1. Asliye Hukuk: tür 1 → 20 dosya, tür 13 → aynı 20'nin 3'ü); 12, 0'daki BAM ceza dairelerini verir. Sormak aynı dosyaları ikinci kez sormaktır |
| Portföy: **Cumhuriyet Başsavcılığı** | ✅ il → savcılık → dosya | ✅ **14 Ekim 2026 canlı denendi**: `POST mobile/avukat/illerigetir {}` (81 il, `illerList`), `POST mobile/avukat/cbsbirimler {ilKodu}` (`birimListesi`: `birimAdi`, `birimId`), `POST mobile/avukat/cbsdosya` gövde `RequestFileList` + `mahkeme` = `birimTuru2` = savcılık `birimId`, `birimTuru3` = `"3"` → Manavgat'ta web'le aynı 3 dosya. `birimTuru*` boşken 0 dosya döner |
| Portföy: Danıştay | ✅ | ✅ |
| Kapalı dosyalar | ✅ ayrı tarama | ✅ ayrı tarama |
| Künye (dava türü, açılış, ilgili dosyalar, keşif/ön inceleme, karar) | ✅ ayrıntılı | ⚠ yalnız tür, durum, açılış/kapanış |
| Taraflar | ✅ tam ad, rol, **vekil** | ⚠ ad, rol; **vekil %17 dolu**, soyadı/TC yok |
| Evrak listesi | ✅ | ✅ (bağlı dosyaların evrakı da gelir; `son20Evrak` yedeği) |
| Evrak içeriği (indirme) | ✅ | ✅ |
| **Tahsilat / reddiyat / harç (para)** | ✅ | ❌ **14 Ekim 2026 denendi**: icra dosyasının `dosya/{id}/1` cevabında yalnız `son20Evrak`, `tumEvraklar`; para/tahsilat/harç/hesap/borç adlı alan yok |
| **İcra hesabı (alacak kalemleri)** | ✅ | ❌ |
| **İcra borçluları** | ✅ | ❌ |
| Safahat (işlem geçmişi) | ✅ dosya başına ücretli/sayılı; ücretsiz yol birim+tarih, hesap başına süre sınırlı | ❌ |
| Borçlu mal varlığı sorguları | ✅ dosya başına günde 5 ücretsiz + 60 dk sınırı | ❌ |
| Duruşmalar | ✅ geniş pencere | ✅ en çok 31 günlük pencere; satırda taraf listesi de var |
| Bildirimler | ✅ son 30 gün | ✅ sayfalı |
| Mazeret, e-duruşma talebi | ❌ | ✅ (yazar) |
| Evrak gönderme | ✅ (yazar) | ❌ |
| Oturum | **~2 sa 55 dk, uzatılamaz** (yoklama uzatmaz); paralel istek oturumu düşürür | erişim kodu **~55 dk** (`expires_in` 3300 sn), yenileme koduyla yenilenir; yenileme kodunun süresi uzamaz (giriş ~7 gün geçerli) |
| Dosya kimliği (`dosyaId`) | her cevapta değişir, saklanmaz | oturumluk, saklanmaz |

Sonuç: **Mobil hızlı ve uzun ömürlü ama eksik; web eksiksiz ama oturumu kısa ve tek tek.** Mobil
portföyün (mahkeme, Danıştay ve savcılık dosyaları) ve günlük takibin (duruşma, bildirim, evrak
listesi) omurgasıdır; web zenginleştirir (para, icra hesabı, borçlular, vekiller, ayrıntılı künye) ve
mobilin göremediği **Yargıtay** dosyalarını ekler.

## 2. Beş kural

1. **Bağlanmak hiçbir şey okumaz.** Okumayı yalnız şunlar başlatır: (a) ilk kurulumun portföy listesi
   (bir kez), (b) kullanıcının açtığı tek dosya, (c) kullanıcının bastığı bir düğme, (d) otomatik okuma
   açıksa zamanlayıcı. Ekranlar (ajanda, tebligat, bildirim, portföy) yalnız kayıtlı veriyi gösterir.
2. **İki kanal birbirini ezmez.** Her bilginin bir sahibi vardır (§3). Sahip olmayan kanal yalnız boş
   alanı doldurur ya da yeni kayıt ekler; hiçbir şeyi silmez, azaltmaz.
3. **Liste ile dosya okuma ayrıdır.** Portföy listesi okumak hiçbir dosyanın ayrıntısını okumaz
   (taraf, evrak, para dahil). Dosya ayrıntısı ayrı bir işin, kuyruğun işidir.
4. **Her iş kendi kanalında kalır.** Web için ayrılan iş (para, hesap, borçlu, Yargıtay) web yoksa
   bekler; mobile geçip "tamamlandı" sayılmaz. Kullanıcının başlattığı bir iş seçtiği kanalda kalır:
   mobil kurulum web bağlansa da mobilde sürer; web tamamlaması web düşerse durur.
5. **Her okuma ölçülür ve kaldığı yerden devam eder.** Bölüm bölüm işaretlenir; başarılı bölüm tekrar
   okunmaz; eksik kalan liste "eksik" olarak görünür.

## 3. Bilgi sahipliği

| Bilgi | Sahibi (yazar, günceller) | Diğer kanal |
|---|---|---|
| Dosya kimliği (mahkeme + esas, folded) | ikisi de; eşleşme anahtarı | — |
| Durum (açık/kapalı) | listede gören kanal; **yalnız açık↔kapalı değişince** güncellenir; web'in ayrıntılı durum metni korunur | aynı kural |
| Web adresi (`birimId`, web birim kodları) | web | mobil kendi kodlarını ayrı alanlarda tutar |
| Ayrıntılı künye | web | mobil boş alanı doldurur |
| Taraflar ve vekiller | web | mobil yeni taraf ekler, boş alan doldurur; vekili/tam adı silemez |
| Evrak listesi | ikisi (anahtar: `birimEvrakNo`, yoksa ya da "0" ise `evrakId`) | yalnız ekler; listede görünmeyeni silmez |
| Para, icra hesabı, borçlular | **yalnız web**; üçü ayrı bölüm, biri hata verirse diğerleri silinmez | **dokunamaz** |
| Duruşmalar | ikisi; eşleşme dosya + birim + dakika | yalnız tam web penceresi kendi penceresindekini silebilir |
| Bildirimler | ikisi | eklenir, boş alan doldurulur |
| Yerel: indirilen dosyalar, okundu, notlar, temsil seçimi | kullanıcı/cihaz | UYAP cevabı dokunamaz |

"Boş" üçe ayrılır ve ayrı saklanır: **okundu ve boş**, **bu dosya türünde yok/izin yok**, **alınamadı**.
Yalnız ilk ikisi "tamamlandı" sayılır.

## 4. İşler

| İş | Kanal | Ne okur | Kaç istek |
|---|---|---|---|
| **L1 Mahkeme, Danıştay ve savcılık portföy listesi** | mobil; mobil yoksa web | mahkeme dosyaları (mobilde yargı türleri **1, 0, 2, 6, 26, 11, 25**; 12 ve 13 tekrar olduğu için sorulmaz) + Danıştay + savcılık dosyaları (bilinen savcılıklar; 30 günde bir 81 il) (yalnız açık; kapalılar yalnız kullanıcı Dava Dosyalarım'da isteyince ayrı tarama). Taraf yok (ilk kurulum hariç, §6). | mobil ~150–400 (birim/mahkeme/sayfa) + savcılıklar, web ~60 + sayfalar |
| **L2 Web'e özgü liste** | web | **yalnız** Yargıtay daireleri (mobil yokken mahkemeler ve savcılıklar L1'in web yoludur; L2 bunları ikinci kez taramaz) | onlarca |
| **D Duruşmalar** | ikisi | −30/+90 gün | web 5, mobil 4–5 |
| **B Bildirimler** | ikisi | yeni bildirimler; metni olmayanların metni | birkaç + en çok 25 |
| **Z Dosya zenginleştirme** (bölüm bölüm) | bölümün sahibi | künye, taraflar, evrak listesi (ikisi) / para, hesap, borçlular (web) | dosya başına web 6–9, mobil 2–3 |
| **E Evrak indirme** | ikisi | seçilen evrak | evrak başına 1 |
| **T Tebligat (UETS)** | UETS | tebligat ve paketler; **UYAP'a taraf sormaz** (taraf yoksa Z kuyruğuna ekler) | — |

## 5. Tetikleyici → izin verilen iş

`O` = otomatik okuma. "Kuyruğa ekler" = Z kuyruğuna öncelikli iş koyar, okumaz.

| Tetikleyici | O kapalı | O açık |
|---|---|---|
| Uygulama açılışı, oturum geri alma, başka cihazdan oturum | **hiçbir şey**; yalnız kullanıcının daha önce başlattığı ve kullanıcının durdurmadığı iş (kurulum, web tamamlaması) kendi kanalı bağlıysa kaldığı yerden sürer | aynı + süresi gelen D (günde 1), B (saatte 1), L1/L2 (haftada 1) |
| Elle giriş (web ya da mobil) | portföy **hiç okunmadıysa** ilk kurulum (§6); yoksa **hiçbir şey** | aynı + süresi gelenler |
| Ajanda / tebligat / bildirim / portföy sayfasını açmak | **hiçbir şey** (kayıtlı veri gösterilir) | hiçbir şey (zamanlayıcı zaten çalışır) |
| Dosya sayfasını açmak | **yalnız o dosya**, eksik ya da 24 saatten eski bölümleri, sahibi bağlıysa; en çok 3 dk'da bir | aynı |
| "UYAP'tan tazele" (dosya) | o dosyanın bütün bölümleri | aynı |
| "Portföyü yenile" | L1 + L2 (en çok 3 saatte bir); **dosya okumaz** | aynı |
| **"Senkronize et"** (ana sayfa, bağlantı çubuğu, portföy; 23 Aralık 2026) | L1/L2 + D, ardından **yeni evrak denetimi** (§7.1) | aynı |
| "Duruşmaları / bildirimleri yenile" | D / B | aynı |
| "Eksik bilgileri tamamla" (yeni düğme) | Z kuyruğundan **bir parti** | aynı |
| Yeni dosya bildiren "Vekil Kaydı" bildirimi | portföy listesine eklenmesi için **uyarı** gösterir; okumaz | L1/L2 yalnız ilgili birim için; dosya Z kuyruğuna |
| Duruşma listesinde yeni dosya | dosya portföye "duruşmadan gelen" olarak eklenir; **okunmaz** | Z kuyruğuna |
| Zamanlayıcı (5 dk) | **çalışmaz** | B saatte 1; D günde 1; L haftada 1; Z: günde en çok bir parti, gece yok |
| Telefon arka plan görevi | çalışmaz | yalnız B; **asla L/Z** |
| Diğer cihazdan veri | UYAP'a sormaz; yalnız gelen kayıtta **açıkça işaretli** bölüm sonuçlarını alır (verinin varlığından kanal tahmini yapılmaz) | aynı |
| Paylaşılan dosya / görev evrakı | yalnız istenen evrak (E); kimlik bilinmiyorsa yalnız dosyayı bulma + evrak listesi, **tam okuma değil** | aynı |
| Editör penceresi | hiçbir şey; yalnız kullanıcının istediği tek dosya/evrak | aynı |

## 6. İlk kurulum

Kararlar (14 Ekim 2026): mobil **önerilir** (zorunlu değil); evrak listeleri kurulumda gelir; web
tamamlamasını **kullanıcı başlatır**.

0. Karşılama: *"Dosyalarınızı UYAP'tan getirelim. UYAP Mobil ile başlamanızı öneririz: dosya listeniz
   ve müvekkilleriniz birkaç dakikada gelir. UYAP Web daha sonra Yargıtay dosyalarını ekler; tahsilat,
   reddiyat, icra hesabı ve borçlu bilgilerini tamamlar."* Seçenekler: **UYAP Mobil ile başla**
   (önerilen) · UYAP Web ile başla · Şimdilik geç.
1. **Portföy listesi** (mobil L1, 150–400 istek, ~5–10 dk): tür 1, 0, 2, 6, 26, 11, 25 + Danıştay +
   savcılıklar; yalnız açık dosyalar. İlerleme: "Mahkemeler 34/145 · 412 dosya bulundu". Ardından **D**.
2. **Taraflar / müvekkiller** (mobil `taraflar`, dosya başına 1 istek, listedeki `dosyaId` ile).
3. **Evrak listeleri** (mobil `dosya/{id}/1`, dosya başına 1 istek); sıra: duruşması yakın → açık icra →
   diğerleri. Taraf bölümü tamamlanan dosyada taraflar **tekrar okunmaz**.
   Süre (istekler arası ort. 1,5 sn + ağ): **563 dosya ~35–40 dk, 1000 dosya ~1 sa.**
   1–3 tek bir **Kurulum işi**dir (§11.3): kullanıcı başlattığı için O kapalıyken de çalışır; uygulama
   bu sırada kullanılabilir, liste geldikçe görünür; kesilirse kaldığı yerden sürer. Kurulum, dosya
   okumak için bugünkü tam `refresh()`i **kullanmaz**; kanalı sabit, bölüm seçen okuyucuyu kullanır.
4. Kurulum bitince: *"563 dosya ve 210 müvekkil geldi. Para, icra hesabı, borçlular ve Yargıtay
   dosyaları için UYAP Web ile tamamlayın."* **[UYAP Web ile tamamla]**: L2 (Yargıtay) + web Z
   (para, hesap, borçlular, vekiller, künye; evrak listesi mobilden **tam** geldiyse atlanır);
   ~10 sn/dosya (563 → ~1,5 sa, 1000 → ~3 sa). Web oturumu ~2 sa 55 dk olduğundan **oturumlar arası
   devam normal yoldur**: oturum kapanınca durur, sonraki web girişinde kaldığı yerden sürer.
5. Yalnız web ile başlayan: web 1–3'ü yapar (L1'in web yolu + L2 Yargıtay), sonra aynı tamamlama.
   Tazminat komisyonunun web kodu bulunana kadar bu birim "web'de taranmadı" diye **görünür** kalır.

**Müvekkil isimleri:** ilk kurulumda açık dosyaların tarafları listeyle birlikte okunur (yukarıda 2).
Kurulumdaki taraf ve evrak okumaları ilgili bölümleri Z'de "tamamlandı (mobil)" işaretler; web
tamamlaması yalnız web'in sahip olduğu bölümleri ve vekil bilgisini ekler.
Mobil taraflarda vekil alanı yalnız vekili olan tarafta doludur (ölçüm: 486 tarafın 83'ü); avukatın
müvekkillerinde vekil avukatın kendisidir, tespit bununla yapılır. Bulunamayanlar web
zenginleştirmesinde (vekilli tam taraf listesi) düzelir. Sonradan portföye giren dosyanın tarafları
da Z'nin ilk bölümü olarak okunur.

## 7. Zenginleştirme kuyruğu (Z)

- İş anahtarı: **dosya + bölüm + kanal** (künye, taraflar, evrak listesi, para, hesap, borçlular;
  "mobil taraflar alındı" ile "web vekilleri tamamlandı" ayrı satırdır). Her satırda sonuç türü
  (§11.2), kapsam (tam / kısmi, ör. yalnız `son20Evrak`), son başarı, son deneme, sonraki deneme,
  deneme sayısı. Bölüm verisi ile başarı işareti **aynı yazmada** kalıcılaşır.
- Bölüm kanalı sabittir: para/hesap/borçlular web; diğerleri web varsa web, yoksa mobil (mobil sonucu
  web bölümünü "tamamlandı" saymaz).
- Sıra: kullanıcının açtığı dosya → duruşması 31 gün içinde olanlar → açık icra dosyaları → diğer açık
  dosyalar → eski bilgilerin yenilenmesi (yaşlanan iş öne geçer). Kapalı dosyalar kuyruğa yalnız
  kullanıcı isteyince girer.
- **Sınır dosya sayısında değil, hızdadır.** Tek istek, toplu işte istekler arası 1–2 sn (mevcut
  `UyapPace` arka plan hızı; kullanıcı başlatsa da toplu iş bu hızda), hata olunca artan bekleme. İlk
  web zenginleştirmesinde dosya başına ~7 istek (dosyayı bulma, izinler, künye, taraflar, para, hesap,
  borçlular; evrak listesi mobilden tam geldiyse atlanır) → dosya başına ~10 sn; 1000 dosya ~3 saat
  yalnız bekleme, yani **iki web oturumu**.
- **Kullanıcının başlattığı "Eksik bilgileri tamamla":** dosya ya da gün sınırı yok; oturum kapanana,
  hata sınırına ya da kullanıcı durdurana kadar sürer; sonra kaldığı yerden devam eder.
- **Otomatik mod (O açık):** yalnız web'den bir kez tamamlanmış dosyaların eskiyen (7 günden eski ya
  da başarısız) web bölümlerini tazeler; günde en çok açık dosyaların yedide biri (en az 10), gece
  yok. İlk doldurmayı otomatik mod yapmaz. (Ölçüm, 562 dosya: günde 410–580 istek, 10–14 dk.)
- Elle tek dosya (dosyayı açmak, "UYAP'tan tazele") hiçbir sınıra sayılmaz.
- Oturum kapanınca kuyruk **duraklar**; tamamlanan bölümler kayıtlıdır; mobile geçilmez.
- Hata: oturum bitti → dur, giriş iste. 429 → bekle. Ağ/5xx → artan bekleme, partide en çok 1 tekrar.
  Dosyaya özgü hata → 7/30/90 gün sonra tekrar. "İzin yok/desteklenmiyor" → açıklamalı sonuç, tekrar yok.
- İlerleme: *"Web bilgileri 153/563 dosyada tamamlandı · bu partide 24/50 · 7 dosya kısmen."*

### 7.1 Yeni evrak denetimi (23 Aralık 2026)

`PortalSync.checkDocuments`: dosyaların **yalnız evrak listesi** (dosya başına 1–2 istek; mobil varsa
mobilden, yoksa web'den). Sıra: listesi okunduktan sonra UYAP bildirimi gelen dosyalar → duruşması 7 gün
önce ile 31 gün sonra arasında olanlar → en uzun süredir bakılmayanlardan açık dosyaların yedide biri.

- **Senkronize et** ile: her basışta (son bir saatte okunan duruşmalı dosyalar atlanır).
- **O açık:** günde bir, gece yok; saatlik bildirim okumasında adı geçen dosyaya hemen. Evrak listesi hiç
  okunmamış dosyaya kendiliğinden bakılmaz (ilk doldurma kurulumundur). Telefon arka planı çalıştırmaz.
- Ölçüm (562 açık dosya): 81 istek, ~2 dk. Web'in haftalık turu, mobilin o hafta tam okuduğu evrak
  listesini yeniden sormaz.
- **Yeni sayılan:** önceki listede olmayan evrak. Önceki liste boşsa (kurulum önce tarafları okur) yalnız
  o günden sonra onaylananlar; bir seferde 10'dan çok eski tarihli evrak çıkarsa liste tamamlanmıştır,
  onlar yeni sayılmaz (`case_news.dart`). Eski Folio'nun bütününü yeni işaretlediği kayıtlar okunurken
  onarılır.
- **Bildirim:** eşitlemede bulunan ya da kendi başka cihazından gelen yeni evrak için; tebliğ mazbatası,
  tebligat ve makbuzlar için değil. Avukatın kendi açtığı dosyada bulunan evrak bildirilmez.

## 8. Portföyün eksiksiz olduğuna güvenmek

- Her liste sonunda **beklenen toplam ile gelen sayı** karşılaştırılır (web `[kayıtlar, TOPLAM]`).
  Sayfa sınırına takılan liste (mobil 20 sayfa, web 40 sayfa) **"eksik"** işaretlenir ve ekranda görünür.
- Liste "tam" sayılması için bütün birimlerin hatasız gelmesi gerekir; hata veren birim adıyla gösterilir.
- **Çapraz kontrol:** iki kanal bağlıyken haftada bir, mobil listedeki mahkeme dosyaları ile web
  listesindekiler sayıca karşılaştırılır (web yalnız toplam sayıyı sorar, ayrıntı okumaz); fark varsa
  kullanıcıya gösterilir.
- **Kapanan dosya:** yalnız **aynı kapsamın eksiksiz** açık taraması (aynı kanal, aynı birim, hatasız,
  sayfa sınırına takılmamış) dosyayı göstermezse "kapandı olabilir" işaretlenir; kısmi liste,
  Yargıtay kapsamı ya da duruşmadan eklenmiş kayıt için yokluk kapanma sayılmaz. Doğrulama: dosya
  açılınca ya da kullanıcının Dava Dosyalarım'da başlattığı kapalı taramasında. "Kapandı olabilir"
  dosyalar Z'ye otomatik girmez. Dosyalar asla sessizce silinmez. Kanal/birim başına `lastSeen` ve
  son tam tarama tutulur.
- Portföy kaynağı her dosyada görünür: web listesi / mobil listesi / duruşmadan / paylaşılan / görev.

## 9. Bugünkü tetikleyicilerin yeni karşılığı

Numaralar [uyap-senkron-haritasi.md](uyap-senkron-haritasi.md) §2'deki satırlar.

| Bugün | Yeni |
|---|---|
| 3/4 bağlantı → `syncWeb`/`syncMobile` | §5 ilk satırlar; O kapalıysa hiçbir şey |
| 6 ekranlardaki giriş çağrıları | **kaldırılır**; ilk kurulum dışında bir şey çağırmaz |
| 12 ajanda açılışı → senkron | **kaldırılır** |
| 13/14 `syncWeb`/`syncMobile` sonundaki `_fill`, `_fillOnly` | **kaldırılır**; dosya okuma yalnız Z kuyruğu ve tek dosya |
| 13 portföy sırasında sayfa başına taraf isteği (`_partiesOf`) | **kaldırılır**; taraflar Z'de |
| 16 bildirimdeki "Vekil Kaydı" → tam portföy | O kapalı: uyarı; açık: ilgili birim |
| 17 UETS'nin UYAP'a taraf sorması | **kaldırılır**; Z kuyruğuna eklenir |
| 18 dosya açılışında 30 dk kuralı | eksik/24 saatten eski bölümler, 3 dk bekleme |
| 21 ajandadaki duruşma senkronu | o dosyanın tek dosya okuması (kayda da yazar) |
| 23 "Tümünü tazele" | "Eksik bilgileri tamamla" partisi |
| 24 `enrichOnWeb` | O açıksa günde bir Z partisi |
| 25 seçiciden içe alma | portföy tablosuna da yazar |
| bildirim sayfası açılışı (`uyap_notices_page.dart:73`) | açılış çağrısı kaldırılır; "Yenile" → B |
| tebligat sayfası açılışı (`uets_page.dart:184`) | açılış çağrısı kaldırılır; "Yenile" → T |
| ajandada duruşma yenileme (`agenda_page.dart:1580`) | yalnız D |
| kanal çubuğunun ortak senkron düğmesi (`channel_bar.dart:345`) | "Portföyü yenile" (L1+L2) + D + B; dosya okumaz |
| portföy yenileme / boş portföyden içe alma (`portfolio_page.dart:204`, `uyap_cases_page.dart:149`) | L1/L2; ayrıntı yalnız seçilen dosyalara |
| ana sayfa, masaüstü, ayarlardaki elle çağrılar (`home_page.dart:2832`, `desktop_home.dart:840`, `settings_page.dart:633`) | düğmenin adındaki iş; giriş sonrası çağrı değildir |
| otomatik ayarı açma, zamanlayıcı, öne gelme (`portal_sync.dart:308`, `:169`, `home_page.dart:944`) | §5 vade ve kapsam kuralları |
| telefon arka plan bildirimi (`background_notices.dart:153`) | yalnız B; L/Z asla |
| başka cihazın kayıt aktarımı (`uyap_own_sync.dart:168`) | yalnız açık bölüm sonuçları (§11.4) |
| paylaşılan / görev evrakı indirme (`shared_cases.dart:343`, `task_package.dart:103`, `uyap_case_panel_controller.dart:828`) | E: kimlik çözme + evrak listesi; tam `refresh()` değil |
| kalıcı `portfolio_closed` ayarı (`portal_sync.dart:2011`, `:1548`, `:1930`) | **kaldırılır**; kapalı tarama yalnız kullanıcının başlattığı ayrı iş |

*Uygulandı (14 Ekim 2026, 3. adım):* `_fill`, `_fillOnly`, `_partiesOf`, `_partiesFirst`, `_unfilled`
ve UETS'nin UYAP'a taraf sorması (`_fetchMissingParties`) kaldırıldı; `syncWeb`/`syncMobile` yalnız
duruşma + listedir. Ekranlardaki giriş sonrası çağrılar, ajanda ve bildirim sayfası açılışı
kaldırıldı; ajandada "Duruşmaları yenile" → `refreshHearings` (yalnız D). Vekil Kaydı: O kapalıyken
`newCaseNotice` (uyarı ekranı 4. adımda), O açıkken ve telefon arka planı değilken portföy. Dosya
sayfası açılışı → `readOpened` (eksik/kısmi/başarısız/24 saatten eski bölümler, 3 dk'da bir). Henüz
duruyor: `portfolio_closed` ayarı ve kapalı tarama (5. adım); UETS sayfası açılışında UETS okuması
(UYAP'a sormaz).

## 10. Karar bekleyenler

1. ~~Mobil savcılık uç noktaları denensin mi?~~ Denendi, çalışıyor (§1). Savcılık listesi mobilde;
   web'e yalnız Yargıtay ve zenginleştirme kalır.
2. ~~Taraflar ilk kurulumda mı?~~ **Evet**, açık dosyaların tarafları listeyle birlikte (§6).
3. ~~Parti sınırları?~~ **Dosya sınırı yok, hız sınırı var**; kullanıcının başlattığı tamamlama
   sınırsız ve devam ettirilebilir; otomatik mod günde en çok 200 dosya (§7).
4. ~~Kapalı dosyalar?~~ **Yalnız kullanıcı Dava Dosyalarım'da isterse**; otomatik hiçbir yerde yok.
5. ~~Kurulum ekranı?~~ Maket onaylandı (14 Ekim 2026).

## 11. Codex denetimi (14 Ekim 2026) — uygulamaya geçmeden kesinleşenler

Codex (gpt-6.1-sol) planı koda karşı denetledi; aşağıdakiler planın parçasıdır.

**11.1 Tek birleştirme sözleşmesi.** §3'teki sahiplik bütün yazma yollarında uygulanır: portföy satırı
(`PortalCase.merge`), taraf tablosu (`case_party`), dosya kaydı (`UyapCaseStore`), cihazlar arası
aktarım. Bugünkü açıklar:
- `case_party` web ve mobil için aynı `source: 'uyap'` ile yazılıyor, eşit önceliktekiler silinip
  yeniden yazılıyor → mobil taraf okuması web vekilini siler. Kaynak `uyap_web` / `uyap_mobil` ayrılır;
  mobil web satırını silemez, yalnız ekler ve boş alanı doldurur.
- `UyapCaseStore` web okumasında taraf ve evrak listesini bütünüyle değiştiriyor → birleşir (§3).
- İcra: hesap ve borçlular ayrı bölümdür; biri alınamazsa eskisi korunur (bugün boş borçlu listesi
  eski hesabın yerine geçebiliyor).
- Mobil ve web'in ortak `yargiTuru/yargiBirimi` alanları: web adresi web'indir; mobil kendi kodunu
  ayrı anahtarda tutar.

**11.2 Sonuç türleri.** Her bölüm okuması dört sonuçtan birini üretir: `okundu` (tam ya da kısmi
kapsamla), `boş` (okundu ve gerçekten boş), `yok` (izin yok / bu türde desteklenmiyor),
`alınamadı`. Beklenen alanı olmayan cevap (bugün mobil `_list` boş liste, `caseDocuments` `{}` dönüyor)
`alınamadı`dır, `boş` değil. Yalnız `son20Evrak` gelen evrak listesi **kısmi**dir; tam sayılmaz, web
evrak bölümü atlanmaz. Geçici izin kaybı süresiz "yok" sayılmaz.

**11.3 Kullanıcı işi.** Kurulum ve web tamamlaması kalıcı bir iş kaydıdır: kanal, aşama, kapsam,
ilerleme, durma nedeni (`oturum düştü`, `kullanıcı durdurdu`, `kullanıcı bağlantıyı kesti`,
`uygulama kapandı`). Yeniden bağlanmak **yeni okuma başlatmaz**; yalnız durma nedeni "kullanıcı
durdurdu" olmayan işi kendi kanalında sürdürür. Devam işareti dosya sıra numarası değil, liste için
birim/sayfa kapsamı, dosyalar için bölüm sonuçlarıdır; yeni oturumda kimlikler yeniden çözülür.
Kullanıcı durdurunca bekleyen istek iptal edilir; eski oturumdan dönen cevap işi ilerletmez. Web'in
bütün oturum kayıpları (GET hata yolu dahil) tek ortak hata türüne çevrilir.

**11.4 Cihazlar arası.** Aktarılan kayıt bölüm sonuçlarını (kanal + tarih + kapsam) taşır; alan cihaz
yalnız bunları kabul eder, para/icra varlığından "web'de okundu" çıkarmaz. Aynı kullanıcının iki
cihazı aynı uzun işi aynı anda çalıştırmaz: işi başlatan cihaz iş kaydına kendini yazar, diğeri
yalnız ilerlemeyi gösterir.
*Uygulandı (14 Ekim 2026):* bölüm sonuçları dosya kaydıyla birlikte `bolumler` olarak gider; kayıt
içeriği değişmeden yalnız bölüm sonucu değişirse henüz gitmez (özet, kayıt zamanına bakıyor).
*Uygulandı (16 Ekim 2026):* iş sahipliği ([uyap-is-sahipligi.md](uyap-is-sahipligi.md)). İş kaydı
sahibiyle kendi cihazlar arasında gider (`uyap-is`); sahip 60 sn'de bir haber verir. Öbür cihaz
işi yalnız gösterir, kendiliğinden başlatmaz ya da sürdürmez; avukat "Bu bilgisayarda devral" der.
Ayrı ağlardaki iki cihaz birbirini duyamaz; karşılaşınca tek sahip kalır.

**11.5 Kimlik.** Dosya eşleşmesi `caseKey` (folded mahkeme + esas) üzerindedir; kanalların mahkeme
adı farklıysa alias tablosu tutulur, kayıt dosyası anahtarı aynı normalizasyonu kullanır. Evrak
anahtarı: kaynak dosya + `birimEvrakNo`; numarasızsa içerik alanları (bugünkü kod gibi);
oturumluk `evrakId` anahtar olmaz.

**11.6 Savcılık.** Mobil savcılık yalnız listeleme değildir: kimlik çözme (`MobileCaseFinder`),
kanal tablosundaki taraf/evrak/indirme yetenekleri ayrı doğrulanır; doğrulanana kadar savcılık
dosyasının ayrıntısı web bölümüdür.
*Ölçüldü (14 Ekim 2026, canlı, Manavgat CBS'nin 3 açık dosyasından ilki):* liste satırı
`dosyaTurKod` 16 taşır; `taraflar` (yalın da `dosyaTurKod` ile de) HTTP 200 içinde `status` 500,
`errorCode` `PRTL_GNL_1-1`, "Bu dosya üzerinde ilgili işlemi yapma yetkiniz bulunmamaktadır."
döner; `dosya/{id}/1` boş `tumEvraklar` ve boş `son20Evrak` döner. Sonuç: **mobil savcılık
dosyasında yalnız listeleme yapar**; taraf ve evrak web'indir (bugünkü davranış doğru).

**11.7 Mobil oturum.** `auth/refresh` hız kuyruğundan geçer; 429 alınca token silinmez, beklenir.

**11.8 Uygulama sırası.**
1. Bölüm + kanal sonuç kaydı ve ezmeyen birleştirme (11.1, 11.2).
2. Kanalı sabit, bölüm seçen okuyucu; kurulum ve E yollarını tam `refresh()`ten ayırmak (11.3).
3. Tetikleyicileri §5/§9'a göre ayrıştırmak; `_fill` ve ekran çağrılarını kaldırmak.
4. Kullanıcı işi (kurulum, web tamamlaması) ve kurulum ekranı.
5. Mobil türler 26/11/25, mobil savcılık (11.6), kapalı tarama ayrı iş.
6. Kesinti, iki kanal, iki cihaz, kısmi evrak, hesap/borçlu hata senaryolarının testleri.

*Uygulandı (14 Ekim 2026):* 1–6 kodda. Mobil türler `[1, 0, 2, 6, 26, 11, 25]`; mobil savcılık
listesi (`illerigetir` → `cbsbirimler` → `cbsdosya`; ilk seferde ve ayda bir bütün iller, arada yalnız
dosya bulunan savcılıklar; birim kodu yazılmaz, ayrıntısı web bölümü kalır). Kalıcı
`portfolio_closed` ayarı kaldırıldı; "Kapalı dosyaları getir" (`scanClosed`) tek seferlik, yalnız
liste. Web yalnız-web okuması savcılıkları ve satış/arabuluculuğu da okumaya devam eder (birleşir,
istek azdır); daraltmak canlı karşılaştırmadan sonra.

## 12. Codex uygulama denetimi (14 Ekim 2026)

Codex (gpt-6.1-sol) uygulamayı denetledi (25 bulgu). Düzeltilenler: iş nesli (`_jobGen`) ile
duraklat/sürdür/bırak yarışı; liste aşaması tazelik denetimi ve `listGaps`; okunamayan dosya kalınca
iş `incomplete` durur (bölüm başına 3 deneme, sonra vazgeçilir, açılışta okunur); her dosyanın
bölümleri okunmadan hemen önce yeniden hesaplanır; web kurulumu mobil bağlıyken de bütün listeyi
okur; günlük zenginleştirme yalnız eskiyen web bölümleri, sabit kanal, günde en çok açık dosyaların yedide biri (önce 500 idi);
"Tümünü tazele" kanalı sabit; taraf eşleşmesi rol uyumu ve tek eşleşme ister (belirsiz kısa adda
vekil taşınmaz); mobil taraf yalnız ekler; taraflar yalnız okunduklarında kanal adıyla yazılır;
web bölümleri birbirinden bağımsız sonuçlanır; mobil evrak/taraf cevap şeması sıkılaştı (yalnız
son 20 → kısmi); 20 sayfayı aşan ya da tekrar eden mobil liste eksik sayılır; `complete` son
sonucun başarısını ister; savcılık dosyalarının ayrıntısı mobilden okunmaz (kimliği verilmez);
mobil indirme tekrarı yalnız evrak listesi ve kimliği yeniden çözer; taraf okumasından sonra süre
aidiyeti yerelde yenilenir; Vekil Kaydı uyarısı ana ekranda ("Portföyü yenile"); otomatik okuma
kapatılınca bekleyen okuma başlamaz; kapalı tarama yalnız listeler tam geldiyse damgalanır ve
savcılıklarda bütün illere bakar; kurulum ekranında "Bağlan ve sürdür", mevcut portföy için
"Yalnız UYAP Web ile tamamla"; "Şimdilik geç" eski okumayı başlatmaz; indirilmiş evrak yeni listede
yoksa da listede kalır; ajandadaki dosya güncellemesi oturum kimliğini çözer.

Ertelenenler (mimari değişiklik, canlı ölçüm ister):
- ~~İki cihazın aynı uzun işi çalıştırmasını önleyen sahiplik ve paylaşılan ilerleme (11.4).~~ —
  yapıldı (16 Ekim 2026): [uyap-is-sahipligi.md](uyap-is-sahipligi.md).
- Liste aşamasında birim/sayfa düzeyinde devam (bugün liste yeniden okunur ya da 3 saat içinde
  okunduysa atlanır).
- ~~Bölüm sonuçlarının kayıttan bağımsız aktarımı~~ — yapıldı: özet, kaydın ve bölümlerin en geç
  zamanını taşır.
- Mobil ve web birim kodlarının ayrı alanlarda tutulması (`yargiTuru/yargiBirimi` ortak; arabuluculuk
  mobilde 25, web'de 13).
- Başka cihazdan gelen kaydın alan alan, kanal/tarih sahipliğiyle birleştirilmesi (`adoptChecked`).
- ~~Ajandadaki "Dosyayı güncelle"nin bölüm okuyucusuna taşınması~~ — yapıldı: `syncCase` kanalı
  sabit `readSections` ile okur, kaydı/tarafları/bölümleri ve ajandanın evrak özetini yazar.

## 13. Listelenmiş ama tek tek okunmamış dosyalar (15 Ekim 2026)

Bulgu (kullanıcının bilgisayarı, `portal.sqlite` ve `uyap-senkron.log`): 12 Ekim'de eski kod web
portföyünü eksiksiz okudu (563 dosya, tarafları listeden), sonra dosyaları tek tek okurken web
oturumu kapanınca 98. dosyada durdu; 13–14 Ekim'deki denemeler de yarım kaldı. 14 Ekim'deki yeni
tasarımda dosya okuma yalnız işe bırakıldı, ama kurulum yalnız portföy **hiç okunmamışsa**
öneriliyor. Sonuç: açık 557 dosyanın 333'ü hiç okunmadı ve "Portföyü yenile" (§5: dosya okumaz)
onları hiç getirmedi.

Eklenenler:
- **Eksik bilgileri tamamlama işi** (`UyapJobKind.fill`, `PortalSync.startFill`), kanalı kullanıcı
  seçer; dosyalar başlarken sabitlenir (`UyapJob.cases`, `dosyalar`); liste yeniden okunmaz:
  - **UYAP Mobil:** dosya kaydı olmayan açık dosyalar; taraflar → evrak listeleri (Yargıtay/savcılık
    web'i bekler). Para gelmez.
  - **UYAP Web:** parası web'den hiç gelmemiş açık dosyalar (kayıt yok ya da kayıtta para yok, web'in
    para bölümü "okundu/yok" değil); web'de okunmamış bütün bölümler, mobilden tam gelen evrak
    listesi hariç.
  Kurulum işinin aşamalarını ve devam kurallarını kullanır. Dosya açılışı (§5) web bağlıysa web'de
  hiç okunmamış ya da 24 saatten eski bölümleri (para dahil) zaten okur.
- **Mobil savcılık taraması kaldığı yerden sürer:** bütün illerin taraması ~20 dk sürüyor ve
  kesilince baştan başlıyordu. Her il bitince `mobile_prosecutor_scan` (başlangıç + taranan iller)
  ve bulunan savcılıklar yazılır, dosyaları hemen portföye girer; sonraki okuma kalan illerden
  sürer (30 gün içinde). Bilinen savcılıklar her okumada önce sorulur. İlerleme "Savcılıklar · il
  x/81" olarak görünür.
- **UYAP durumu** (Dava Dosyalarım ⋮ menüsü; okunmamış dosya varsa sayının yanında bağlantı):
  son eksiksiz liste okuması, eksik kalan deneme, **başlayıp bitmeyen liste okuması**
  (`list_started:<kanal>`), tek tek okunan/okunmayan sayıları, okunamayan bölümler, süren iş ve
  günlüğün son satırları. UYAP'a istek atmaz.
- Günlük: liste okumasının başı ve sonu, mobil listenin aşamaları (mahkemeler, Danıştay,
  savcılık taraması) ve `_run`'ın yakaladığı hatalar `uyap-senkron.log`'a yazılır.
- Hiç okunmamış dosyanın satırında listeden gelen taraflar (`case_party`) gösterilir; dipnot
  "tek tek okunmadı" der.
- **Okunamayan dosya sonraki aşamayı bekletmez** (16 Ekim 2026): 15 Ekim'de 5 dosyanın tarafları
  gelmeyince 314 dosyanın evrak listesi hiç okunmadı. Artık iş bir aşamada kalan dosyaya rağmen
  sonrakine geçer; sonda "bazı dosyalar okunamadı" diye ilk aşamasına dönüp durur, Sürdür yalnız
  kalanları sorar. Gelmeyen bölüm ve sebebi (`panel.error`) günlüğe yazılır.
