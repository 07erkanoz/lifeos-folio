# flutter_quill 11.5.1, Folio yaması

Bu klasör pub.dev'deki `flutter_quill` 11.5.1'in `lib/` klasörüdür; üzerine
yalnız `folio.patch` uygulanmıştır. Uygulama `pubspec.yaml` içindeki
`dependency_overrides` ile bu kopyayı kullanır.

## Neden

Quill bir paragrafın girinti ve boşluklarını yalnız genel stillerden alır.
Word ve UYAP belgeleri ise her paragrafa kendi değerlerini verir. Editör bu
yüzden paragraf öncesi/sonrası boşluğu, ilk satır girintisini ve sağ
girintiyi hiç çizmiyor, sol girintiyi kendi adımına yuvarlıyordu; önizleme
bunları çizdiği için ikisi aynı belgede farklı görünüyordu. 874 gerçek UDF'de
belgelerin %18'inde paragraf boşluğu, %20'sinde sol, %12'sinde ilk satır
girintisi var.

## Ne değişti

- `QuillEditorConfig.lineLayoutBuilder` (`QuillLineLayout? Function(Line)`):
  satırın sol/sağ boşluğunu değiştirir, üst/alt boşluğa ekler ve ilk satır
  girintisi verir. `null` dönen satır eskisi gibi çizilir.
- Düz satırlar (`raw_editor_state.dart`) ve blok içindeki satırlar
  (`text_block.dart`, ör. iki yana yaslı paragraflar) bu kancayı okur.
- `QuillLineLayout.rowHeight`: paragraf işaretinin satırı, piksel olarak.
  Satırın sonuna (sondaki boşlukların önüne) satırın kendi stilinde
  görünmez bir birleştirici konur; UYAP paragraf sonunu da bir parça gibi
  saydığından son satır en az bu kadar olur, boş satır da bununla çizilir.
  Satıra hiç strut verilmez. Strut
  her satırı paragrafın varsayılan boyutuna göre en az yüksekliğe tutuyordu;
  10–11 pt metin bu yüzden fazla aralıklı çıkıyordu. `StrutStyle.disabled`
  da yetmez: 14 px'lik bir yazının satırını taban tutar (punto ölçeğindeki
  12 pt / 14 px satır 15 oluyordu); bir piksellik strut ise imlecin
  yüksekliğini ve yerini kendinden verir. Artık her parça satırını kendi
  stiliyle belirler.

- **Sayfalar** (`widgets/page_geometry.dart`): `QuillEditorConfig.pages`
  verilince satırlar A4 sayfalarına dizilir, UYAP'ın ve basılı sayfanın
  kuralıyla: sayfanın kalanına sığmayan satır bir sonraki sayfaya geçer,
  paragrafın üstündeki boşluk ilk satırıyla gider, altındaki boşluk
  sığmaya sayılmaz. Her çocuğun sayfadaki yeri kısıtlarıyla iner
  (`PagedBoxConstraints`), yeri değişmeyen satır yeniden yerleştirilmez.
  `RenderEditableTextLine` gövdesini yerleştirip satırlarına bakar: ilk
  satır sığmıyorsa bütün satırı iter, sonraki bir satır sığmıyorsa
  `RenderParagraphProxy.pageGaps` ile önüne boşluk açar. Vekil paragrafı
  sayfa sayfa dilimleyerek çizer (dilimler iki satırın harfleri arasından
  kesilir) ve imleç, seçim, tıklama ve dikey ok hareketini boşluklardan
  geçirir. `childAtOffset` artık çocukların yerine bakar; editör son
  sayfanın yazı alanının sonuna kadar uzar.
- **Sayfadaki tablolar** (`QuillPagedHost`, `pagesFromHost`): kısıtlar
  bir satırın içindeki tabloya, tablonun hücresindeki editöre inmez. Satır
  ve uygulamanın tablosu "ev sahibi"dir: altındaki bir nesne sayfalarını
  `pagesFromHost` ile ister, sayfalar ona kendi yerinden bakacak biçimde
  (`QuillPageGeometry.offset`) verilir ve yeri değişince yeniden
  yerleştirilir. Kendi sayfası olmayan (hücredeki) editör sayfalarını böyle
  alır ve son sayfaya uzamaz; sayfalarını kendisi bölen bir tablo taşıyan
  satır bir sonraki sayfaya itilmez.
- İlk satır girintisi boş bir `WidgetSpan`'dir ve paragrafın baştaki
  boşluklarından sonra konur: UYAP o boşlukları ilk satırı doldururken sayar,
  yaslarken yok sayar; Flutter da satırın en başındaki boşluğa aynısını
  yapar. `RenderParagraphProxy` imleç, tıklama, sözcük ve seçim konumlarını
  bu yer tutucuyu atlayarak çevirir; Quill'in geri kalanı belge ofsetlerini
  eskisi gibi görür.
- `QuillLineLayout.hanging` ve `.width`: asılı girinti (UYAP'ın `Hanging`
  özniteliği; ilk satır dışındaki satırlar bu kadar içeriden başlar).
  Flutter bir paragrafa satır satır girinti veremediği için
  `text/hanging_indent.dart` satırı bir `TextPainter` ile `width`
  genişliğinde dizer, ilk satırdan sonraki her satırın başladığı yeri bulur
  ve oraya girinti genişliğinde bir kutu ile görünmeyecek kadar küçük bir bölünmez boşluk
  koyar (kutu satır sonunda kalamasın diye). `width` yoksa (tablo hücresi,
  üst/alt bilgi) asılı girinti çizilmez.
- `QuillLineLayout.leading`: bir liste satırının numarası ya da madde
  işareti yerine uygulamanın çizdiği bileşen. Uygulama listeyi UYAP gibi
  sıradan paragraf olarak dizer ve işareti girinti boşluğuna kendisi çizer.
- `QuillLineLayout.rows`: uygulamanın basılı sayfa kurallarıyla bulduğu
  satır başları. Satır yalnız oralarda kırılsın diye başka her sözcük ve
  sekme önüne birleştirici, satır başlarına sıfır genişlikli boşluk konur.
  Flutter birleştiriciye rağmen her boşlukta kırabildiği için, UYAP'ın
  aşağı aldığı ama Flutter'ın sondaki boşluğu taşırarak yukarıda tutacağı
  sözcüğün ardındaki boşluk uygulamada bölünmez boşluk olarak çizilir.
  Satır başı işareti, önceki satırı bitiren boşlukların önüne konur:
  Skia sıfır genişlikli boşluğu boşluk saymadığı için arkasında kalan
  boşluklar satırın içeriği sayılıyor, iki yana yaslı satır kenara bir
  boşluk eksik yayılıyor, ortalı satır yarım boşluk sola kayıyordu.
- `QuillLineLayout.overhang`: satırın metni kutusundan bu kadar piksel
  geniş dizilir (`EditableTextLine.overhang`). Basılı sayfa satırı
  genişliğin bir üst tam puanına göre tartar; satır kenarı puanın kesri
  kadar geçebilir. Kutu tam genişlikte kalınca Flutter böyle bir satırın
  son harflerini alt satıra atıyordu ("ÇERÇEVES" / "İ"). Uygulama bunu
  yalnız böyle satırı olan paragraflara verir; iki yana yaslı satırları
  bu kadar daha yayılır.
- Aynı dosya satırın UYAP gibi yalnız boşluklarda kırılmasını sağlar:
  sözcük içindeki `/`, tire, `!` ve `?`'den sonra ve boşluksuz gelen açılış
  parantezinden önce görünmez sözcük birleştirici (U+2060; "Manavgat/" ile
  "Antalya", "ettiği," ile "(Sanıklar" ayrılmasın); boşluktan sonra gelen
  `/ : ; , . ! ? ) ] }` öncesine ve açılış parantezinden sonraki
  boşlukların ardına sıfır genişlikli boşluk (U+200B; Unicode LB13/LB14
  "No:33 /Z01"i, "NEDENLER :"u ve "Kiracı ( taahhüt…"ü birlikte aşağı
  atıyordu).
- Asılı girintinin satır sonları, satırın yerleşimini belirleyen her şeyden
  (metin, yazı tipi, boyut, kutu genişlikleri, genişlik) üretilen bir
  anahtarla `_TextLineState`'te saklanır; Quill her tuşta bütün satırları
  yeniden kurduğu için her seferinde yeniden ölçülmez.
- Eklenen tüm karakterler (`LineInsertion` listesi) `RichTextProxy
  .insertions` ile vekile verilir; imleç, seçim, tıklama ve sözcük konumları
  bunlar atlanarak belge ofsetlerine çevrilir.

- Sağ tık menüsü farenin tıklandığı yerde açılır (`EditorState
  .contextMenuRequestPosition`). Klavyeyle açılan menünün konumu seçimden,
  her nokta editörün tam dönüşümünden geçirilerek hesaplanır: Flutter'ın
  `TextSelectionToolbarAnchors.fromSelection`'ı seçimin yerel, ölçeklenmemiş
  konumunu editörün ekrandaki köşesine ekliyordu; sayfa büyütülünce menü
  yukarıda, küçültülünce ekran dışında çıkıyordu.
- Kendisi kaydırmayan (`scrollable: false`) bir editörde imleç hareket
  edince çevreleyen kaydırma görünümlerinden `showOnScreen` ile imlecin
  satırını görünür tutması istenir. Quill bunu yalnız kendi kaydırma alanı
  varken yapıyordu; aşağı okla imleç sayfanın altından kayboluyordu.

- Fareyle sürükleyerek seçim, editörde odak yoksa klavyeyi alır; Flutter'ın
  kendi metin alanları gibi. Quill yalnız tıklamada istiyordu: odak başka
  yerdeyken sürüklenen metin seçili görünüyor, Delete ve Ctrl+B hiçbir
  yere ulaşmıyordu.

- Değişmeyen satırın metni yeniden kurulmaz (`raw_editor_state.dart`,
  `_keptText`). Quill her tuşta belgenin bütün satırlarını yeniden kurup
  her birinin metin aralıklarını baştan üretiyordu. Artık satırın
  `TextLine`'ı, satırın parçaları, onların metni ve stilleri, satır düzeni,
  editörün ayarları ve stilleri aynı kaldıkça saklanıyor. Satırın çerçevesi
  (`EditableTextLine`: seçim, imleç, konum) her karede yine kuruluyor.
  Gömülü öğesi (tablo, resim) ya da çizilmiş liste işareti olan satırlar
  eskisi gibi her seferinde kuruluyor. 600 paragraflık belgede, test
  ortamında tuş başına Dart işi yaklaşık %35 azaldı
  (`tool/profile_typing_test.dart`). Blok içindeki satırlar da
  (`text_block.dart`, `_keptText`; girintili paragraflar, listeler) aynı
  biçimde saklanıyor: docx'lerin paragraflarının çoğu girintili olduğu için
  metnin büyük kısmı bloklarda. 1890 paragraflık bir docx'te gerçek
  derlemede (profile, `tool/typing_bench.dart`) tuş başına arayüz karesi,
  `text_marks.dart` dizini ile birlikte 235 ms'den 51 ms'ye indi.
  Anahtar denetleyiciyi, bağlantı öneklerini ve (satırda ise) bileşik
  yazma aralığını satırın konumuyla birlikte tutar; saklanan satıra başka
  satırın bileşik yazma aralığı verilmez. Gömülü öğeli satırlar (tablolar)
  da saklanıyor: 29 tablolu belgede her tuşta 29 tablo yeniden kurulup
  ölçülüp çiziliyordu. Bunun için `EmbedBuilder.keptBy` eklendi: gömülü
  öğe satırın göremediği neyle çiziliyorsa onu söyler (tablo: saklanan
  bloğu, Word kuralı, salt okunurluk; resim: verisi). `null` diyen gömülü
  öğenin satırı eskisi gibi her seferinde kurulur.
- Liste ya da kod bloğu olmayan satırda `_buildLeading` hemen döner
  (`text_block.dart`); önce satırın bütün delta'sını dört kez üretiyordu.
- Her satır ayrı bir erişilebilirlik sınırı (`text_line.dart`,
  `describeSemanticsConfiguration`): bir satırın değişmesi bütün satırların
  erişilebilirlik birleşimini yeniden toplatmıyor. Okunan metin aynı;
  madde işareti artık maddesinin metniyle tek düğümde.
  Bunlarla aynı docx'te tuş başına arayüz karesi 27 ms.

- **Yazma davranışı, Word ve UYAP gibi** (`test/editor_typing_behaviour_test.dart`):
  - Geri alma (`document/history.dart`): art arda yazılan harfler tek adımdır;
    1,5 saniyelik ara, başka yere geçmek ya da 40 harften sonra yeni sözcük
    adımı bitirir. Quill her 400 ms'de bir adım açıyordu: Ctrl+Z üç dört harf
    siliyor, 100 adımlık sınır 40 saniyelik yazıya yetiyordu (şimdi 1000).
    İmleç geri gelen ya da giden metnin sonuna gider; yalnız biçim
    değiştiyse seçim yerinde kalır (`HistoryChanged.len` null).
  - Enter (`rules/insert.dart`): `AutoExitBlockRule` yalnız liste, alıntı ve
    kod bloğundan çıkarır. Quill hizalamayı ve girintiyi de blok saydığı için
    iki yana yaslı paragraftan sonraki ikinci Enter satır açmıyor, hizayı
    siliyordu. Boş liste maddesinde Enter bir düzey yukarı çıkar, ilk
    düzeyde listeyi bitirir. Başlıktan sonraki satır kalın ve büyük kalmaz.
  - `OwnLineForEmbedRule`, `KeepEmbedLineRule`: tablo ve resim kendi satırında
    kalır. Yanına yazılan metin kendi paragrafını alır, Backspace ve Delete
    komşu paragrafı tablonun satırına çekmez.
  - Yazı tipi: yanında örnek alacak metin yoksa en yakın metnin yazı tipi ve
    boyutu alınır (`_nearestFont`); hepsi seçilip Delete ile silinince de
    korunur. Satırın öznitelikleri harfe yazılmaz.
  - Tab: birden çok paragrafı girintiler, satırın seçili parçasının yerine
    geçer, basılı tutulunca sürer; Shift+Tab girintiyi azaltır. Backspace
    liste maddesinin başında maddeyi listeden çıkarır. Girinti yalnız seçili
    paragraflara uygulanır.
  - Page Up/Down, Ctrl+Page Up/Down: kendisi kaydırmayan editör çevresindeki
    görünümü kullanır (eskiden hata verip duruyordu). Ctrl+↑/↓ paragraf
    paragraf gider. Belge sonunda Ctrl+→ geriye dönmez.
  - ↑/↓ sütununu kısa satırdan geçerken de korur, tablonun üstünden geçer.
  - Fare: üç tıklama paragrafı seçer; çift tıklayıp sürüklemek sözcük sözcük
    seçer ve sonraki tıklamayı yutmaz; seçim geriye doğru da başladığı yerden
    sayılır; Shift+tıklama imleçten seçer; pencerenin altında tutulan fare
    seçmeyi sürdürür; ilk sürüklemede menü açılmaz.
  - Kısayollardan belgeye yazılamayanlar (satır içi kod, kod bloğu, alıntı,
    onay listesi, Başlık 4–6) ve Ctrl+G çıkarıldı.

Uygulama tarafı: `lib/ui/widgets/editor_line_layout.dart`,
`lib/ui/widgets/editor_tab_spans.dart`, `lib/ui/widgets/editor_pages.dart`;
testler: `test/editor_line_layout_test.dart`,
`test/editor_hanging_indent_test.dart`, `test/editor_pages_test.dart`,
`test/editor_page_breaks_test.dart`.

## Quill yükseltilirken

1. Yeni sürümün `lib/` klasörünü buraya kopyalayın.
2. `git apply third_party/flutter_quill/folio.patch` (bu klasörde çalıştırın);
   tutmayan parça olursa elle uygulayın ve `folio.patch`'i yeniden üretin.
3. `flutter test test/editor_line_layout_test.dart
   test/editor_hanging_indent_test.dart` ve tüm test paketi.

`folio.patch`'i yeniden üretmek için pub önbelleğindeki saf `lib/`'i (`a/`)
ve bu klasördekini (`b/`) yan yana koyup
`git diff --no-index --no-prefix a/lib b/lib` alın; yeni dosyaların başlık
satırındaki `b/lib/…`'i `a/lib/…` yapın. Saf kopyaya uygulanınca bu klasörü
birebir vermeli.

Bu klasörde `flutter pub get` / `flutter analyze` çalıştırmayın: paketin
yerelleştirme üreteci `lib/src/l10n` dosyalarını yeniden yazar.
