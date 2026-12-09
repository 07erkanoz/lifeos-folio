# LifeOS Ofis telefon: araç envanteri

9 Aralık 2026. Onaylı taslak: [design/ofis-mobil-taslak.png](design/ofis-mobil-taslak.png). Plan: GELISTIRME.md madde 11.

**Durum:** HAZIR (Android ve iOS'ta çalışıyor, yalnız Ofis'e bağlanacak) · UYARLANACAK (kod var ama masaüstüne göre ya da telefonda eksik) · YENİ (yok)

## Bugünkü Ofis

- Telefonda açılıyor (`main.dart:73`, `packagedAsOfis` → `runOfisApp`). Android kimliği: `com.erkanoz.lifeos_ofis`. iOS'ta Ofis kimliği yok.
- `OfisHome` masaüstüne göre (260 px kartlar, sürükle-bırak); telefon düzeni yok.
- Belgeden ana sayfaya dönüş yalnız masaüstü pencere çubuğundaki "Belgeler" düğmesiyle (`ofis_app.dart:543`). Telefonda geri yolu yok.
- Arşiv (`LibraryController`) yok; arşive bağlı özellikler (vurgular, galeri) Ofis'te kapalı.

## Araçlar

| # | Araç | Durum | Not | Kod |
|---|---|---|---|---|
| 1 | Önizleme: PDF, UDF, Word, ODT/RTF, metin, resim, TIFF, Excel/CSV, .imz | HAZIR | Telefonda dar ekranda akan görünüm | `ui/widgets/file_preview.dart` |
| 2 | Editör: UDF, DOCX, TXT, aynı biçimde kaydet | HAZIR | Telefonda kayıt `PhoneDocumentSave` | `ui/widgets/editor_widget.dart` |
| 3 | Belgede arama | UYARLANACAK | Yalnız PDF görünümünde; UDF/DOCX akan görünümde yok | `pdf_viewer_widget.dart` `_openSearch` |
| 4 | Yazdır | HAZIR | Telefonda tam ekran | `ui/widgets/print_screen.dart` |
| 5 | Paylaş, birlikte aç, içeri paylaş | UYARLANACAK | Önizlemede paylaş yok; iOS'ta "Paylaş → Ofis" (Share Extension) yok | `file_actions.dart`, `editor_widget.dart` `shareAs` |
| 6 | Kameradan PDF | HAZIR | Android ML Kit, iOS VisionKit; Ofis'e düğme bağlanacak | `platform/document_scan.dart` |
| 7 | Resimlerden PDF | UYARLANACAK | Servis hazır; kayıt telefonda çalışmıyor (aşağıda) | `pdf/pdf_tools.dart` `fromImages` |
| 8 | Birleştir | UYARLANACAK | Aynı | `pdf_tools.dart` `build`, `PdfBuilderDialog` |
| 9 | Böl / sayfa çıkar | UYARLANACAK | Aynı | `pdf_tools.dart` `extract`, `PdfPagesDialog` |
| 10 | Sırala, sil | UYARLANACAK | Seçilen sayfalarla yeni PDF; sürükleyerek sıralama `PdfBuilderDialog`'da | aynı |
| 11 | Döndür (kalıcı) | YENİ | Görüntüleyici yalnız ekranda döndürüyor | `pdf_viewer_widget.dart` `_rotate` |
| 12 | PDF'e sayfa numarası | YENİ | Editörde UDF/DOCX için var, PDF'e basma yok | `layout/page_numbers.dart` |
| 13 | Sıkıştır | YENİ (telefonda) | qpdf/jpegtran yalnız masaüstüne paketli; `NativeTools` telefonda `UnsupportedError` | `optimize/optimizer_service.dart` |
| 14 | İmzala | YENİ (telefonda) | Kartla e-imza yalnız masaüstü; Ofis .imz yalnız gösteriyor; PDF'e çizilmiş imza yok | `signing/`, `imz_view.dart` |
| 15 | Filigran | YENİ | | |
| 16 | Şifrele / şifre kaldır | YENİ | | |
| 17 | Not, vurgu | UYARLANACAK | Vurgular arşiv veritabanında; Ofis'te arşiv yok. Not ekleme yok | `annotations/pdf_annotation.dart` |
| 18 | Form doldur | YENİ | | |
| 19 | Metni tanı (OCR) | YENİ (telefonda) | Tesseract yalnız masaüstüne paketli | `ocr/ocr_service.dart` |
| 20 | Dönüştür | UYARLANACAK | Belge/resim → PDF var (kayıt sorunu aynı); PDF → Word editörden; PDF → resim YENİ | `convert/converter_service.dart` |
| 21 | Canlı belge | HAZIR (Android) | iOS'ta denenmedi; evrensel bağlantı (`applinks`) iOS'ta tanımlı değil | `ui/live/ofis_live.dart` |
| 22 | Son belgeler | HAZIR | | `library/recent_documents.dart` |

## Ortak engel: PDF araçlarının kaydı

`savePdfAs` (`pdf_tools_dialogs.dart:18`) `FilePicker.saveFile`'ı bayt vermeden çağırıp sonra dosyaya yazıyor; telefonda file_picker baytı ister. Sonuçtaki "Aç" da masaüstünde ayrı pencere açıyor (`PreviewWindow.open`). Telefonda `PhoneDocumentSave.save` (tarama, yazdırma, dönüştürme bunu kullanıyor) ve sonucu aynı uygulamada açmak gerekiyor. Bu düzelince 7–10 ve 20 telefonda açılır.

## Yeniden kullanılacak telefon parçaları

- Doğrudan: `photo_editor.dart`, `photo_viewer.dart`, `scroll_chrome.dart`, `phone_folder_picker.dart`, `PhoneDocumentSave`, `DocumentIntents`, `DocumentScan`, `FileActions`, `PrintScreen`, `shareAs`.
- Uyarlanarak: `mobile_gallery.dart` (arşive bağlı), `document_home.dart` (avukatlık bölümleri zorunlu; Ofis kendi anasayfasını yazar).

## Sıra

1. **Arayüz:** Telefon anasayfası, geri yolu, önizleme çubukları (Paylaş, Araçlar, Yazdır, Düzenle), Tara, Yeni belge, Araçlar sayfası. Hazır araçlar bağlanır; olmayanlar "yakında" diye görünür.
2. **Kayıt engeli:** `savePdfAs` telefonda `PhoneDocumentSave`; 7–10 ve 20 açılır.
3. **Yeni araçlar:** döndür, sayfa numarası, filigran, şifre, PDF → resim (saf Dart/pdfium ile yapılabilenler önce); sonra imza (çizilmiş), not, form; en son telefonda sıkıştırma ve OCR (ML Kit metin tanıma ya da paketlenmiş araçlar).
4. **iOS Ofis.**
