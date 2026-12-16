import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:evrak_convert/models/document_model.dart';
import 'package:evrak_convert/services/pdf/pdf_service.dart';
import 'package:evrak_convert/services/pdf/pdfium_setup.dart';
import 'package:evrak_convert/services/search/text_extractor.dart';

import 'support/pdfium.dart';

/// ₺ is not in the Liberation fonts that stand in for Times New Roman, Arial
/// and Courier New where those are not installed (Android, iOS, Linux). It
/// came out as an empty box and was lost from the PDF's text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const amount = '12.345,67 ₺';
  DocModel model({bool bold = false, bool italic = false}) => DocModel(
    blocks: [
      for (final family in ['Times New Roman', 'Arial', 'Courier New'])
        DocBlock(
          plainText: 'Vekâlet ücreti: $amount',
          spans: [
            DocSpan(
              startOffset: 0,
              length: 'Vekâlet ücreti: $amount'.length,
              fontFamily: family,
              fontSize: 12,
              bold: bold,
              italic: italic,
            ),
          ],
        ),
      DocBlock(plainText: amount, alignment: DocAlignment.right),
    ],
  );

  Future<(List<int>, List<String>)> export(DocModel m) async {
    final printed = <String>[];
    final bytes = await runZoned(
      () => PdfService.modelToPdfBytes(m),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    return (bytes, printed);
  }

  for (final (bold, italic) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    test('₺ has a font in every family (bold=$bold, italic=$italic)', () async {
      final (_, printed) = await export(model(bold: bold, italic: italic));
      expect(
        printed.where((l) => l.contains('Unable to find a font')),
        isEmpty,
      );
    });
  }

  test('a document without ₺ embeds no fallback font', () async {
    final plain = await PdfService.modelToPdfBytes(
      DocModel(blocks: [DocBlock(plainText: 'Vekâlet ücreti: 12.345,67 TL')]),
    );
    final withLira = (await export(model())).$1;
    expect(String.fromCharCodes(plain).contains('Inter'), isFalse);
    expect(String.fromCharCodes(withLira).contains('Inter'), isTrue);
  });

  test('₺ survives into the PDF text', () async {
    final bundled = pdfiumLibrary();
    if (bundled == null) {
      markTestSkipped('paketlenmiş PDFium yok');
      return;
    }
    PdfiumSetup.pathOverride = bundled;
    addTearDown(() => PdfiumSetup.pathOverride = null);
    expect(await PdfiumSetup.ensure(), isTrue);

    final dir = await Directory.systemTemp.createTemp('folio-pdf-lira-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/ucret.pdf');
    await file.writeAsBytes((await export(model())).$1);
    final result = await IndexTextExtractor.extract(file.path);
    expect(result['state'], 'ready');
    // PDFium starts a new line where the font changes; the sign is there.
    expect(
      RegExp(r'12\.345,67\s*₺').allMatches(result['text'] as String).length,
      4,
    );
  });
}
