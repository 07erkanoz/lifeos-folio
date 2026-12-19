import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx_engine/pdfrx_engine.dart';

import 'package:evrak_convert/models/document_model.dart';
import 'package:evrak_convert/services/editor/doc_delta_map.dart';
import 'package:evrak_convert/services/fonts/document_fonts.dart';
import 'package:evrak_convert/services/pdf/pdf_service.dart';
import 'package:evrak_convert/ui/widgets/editor_image_embed.dart';
import 'package:evrak_convert/ui/widgets/editor_line_layout.dart';
import 'package:evrak_convert/ui/widgets/editor_pages.dart';
import 'package:evrak_convert/ui/widgets/editor_tab_spans.dart';
import 'package:evrak_convert/ui/widgets/editor_table_embed.dart';

import 'pdfium.dart';

/// PDFium for [measureParity], once a run.
Future<void> prepareParity(WidgetTester tester) => tester.runAsync(() async {
  configurePdfiumForTest();
  await pdfrxInitialize();
});

/// Where every letter of [model]'s body is drawn on the preview's page
/// ('pdf', and 'pdfEdited' for the model made back from the editor's text)
/// and in the editor ('editor'), each as [letter, page, x, top, bottom]
/// in points from the text area's corner; an editor letter also says which
/// editor it is in (0 the body, then each table cell) and its line there.
/// The editor is configured as EditorWidget configures it. [png], when
/// given, is where a picture of the editor is written.
Future<Map<String, Object?>> measureParity(
  WidgetTester tester,
  DocModel model, {
  String? png,
}) async {
  await tester.runAsync(
    () => DocumentFonts.loadEditorFamilies(DocumentFonts.modelFamilies(model)),
  );
  final page = model.pageProperties;
  final regions = (await tester.runAsync(
    () => PdfService.regionHeights(model),
  ))!;
  final area = EditorPages.textArea(
    page,
    header: regions.header,
    footer: regions.footer,
  );
  final sheet = EditorPages.sheet(page);

  final pdfRead = await _pdfLetters(tester, model, area, page);
  final pdf = pdfRead.letters;
  final pdfPages = pdfRead.pages;

  // The editor, configured as EditorWidget configures it.
  final pages = EditorPages.geometry(
    page,
    header: regions.header,
    footer: regions.footer,
  );
  final width = sheet.width - page.marginLeft - page.marginRight;
  final mapped = DocDeltaMap.modeldenDelta(model);
  final controller = QuillController(
    document: Document.fromDelta(mapped.delta),
    selection: const TextSelection.collapsed(offset: 0),
  );
  final family = DocumentFonts.family('Times New Roman');
  DefaultTextBlockStyle block() => DefaultTextBlockStyle(
    TextStyle(
      color: Colors.black,
      fontFamily: family,
      fontSize: 12,
      height: 1.15,
    ),
    const HorizontalSpacing(0, 0),
    const VerticalSpacing(0, 0),
    const VerticalSpacing(0, 0),
    null,
  );
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _shot,
              child: SizedBox(
                width: width * EditorPages.pixelsPerPoint,
                child: QuillEditor.basic(
                  controller: controller,
                  config: QuillEditorConfig(
                    pages: pages,
                    textSpanBuilder: EditorTabSpans.builder(pageWidth: width),
                    lineLayoutBuilder: EditorLineLayout.builder(
                      pageWidth: width,
                    ),
                    embedBuilders: [
                      EditorImageEmbed(),
                      EditorTableEmbed(
                        word: () => model.metadata['tabRules'] == 'word',
                        blocks: () => mapped.korunanlar,
                        onChanged: (_, _) {},
                        onFocus: (_) {},
                        onDelete: (_) {},
                        onCellsGone: () {},
                        onPointerInside: () {},
                      ),
                    ],
                    scrollable: false,
                    expands: false,
                    padding: EdgeInsets.zero,
                    customStyles: DefaultStyles(
                      paragraph: block(),
                      indent: block(),
                      lists: DefaultListBlockStyle(
                        TextStyle(
                          color: Colors.black,
                          fontFamily: family,
                          fontSize: 12,
                          height: 1.15,
                        ),
                        const HorizontalSpacing(0, 0),
                        const VerticalSpacing(0, 0),
                        const VerticalSpacing(0, 0),
                        null,
                        null,
                      ),
                    ),
                    customStyleBuilder: (attribute) => attribute.key == 'font'
                        ? TextStyle(
                            fontFamily: DocumentFonts.family(
                              attribute.value as String?,
                            ),
                          )
                        : const TextStyle(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  if (png != null) {
    await tester.runAsync(() async {
      final boundary =
          _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File(png).writeAsBytesSync(data!.buffer.asUint8List());
    });
  }
  final editor = <List<Object>>[];
  const ppp = EditorPages.pixelsPerPoint;
  final editors = tester.allRenderObjects.whereType<RenderEditor>().toList();
  final body = editors.first;
  var lastPage = 0;
  final lines = <List<Object?>>[];
  for (final (e, ed) in editors.indexed) {
    final text = ed.document.toPlainText();
    final lineOf = <int>[];
    var start = 0;
    for (final (n, part) in text.split('\n').indexed) {
      final style = ed.document.collectStyle(start, 0);
      lines.add([
        e,
        n,
        {
          for (final a in style.attributes.values)
            if (a.scope == AttributeScope.block || a.key == 'doc-layout')
              a.key: a.value,
        },
        part.contains('\t'),
        part.runes.where((r) => r < 32 || (r >= 0x2000 && r <= 0x200F)).length,
        part.length,
      ]);
      for (var k = 0; k <= part.length; k++) {
        lineOf.add(n);
      }
      start += part.length + 1;
    }
    for (var c = 0; c < text.length; c++) {
      final ch = text[c];
      if (ch.trim().isEmpty || ch == '￼') continue;
      final caret = ed.getLocalRectForCaret(TextPosition(offset: c));
      final at = body.globalToLocal(ed.localToGlobal(caret.topLeft));
      final n = pages.pageOf(at.dy + 1);
      if (n > lastPage) lastPage = n;
      final top = (at.dy - pages.topOf(n)) / ppp;
      editor.add([
        ch,
        n,
        _round(at.dx / ppp),
        _round(top),
        _round(top + caret.height / ppp),
        e,
        lineOf[c],
      ]);
    }
  }
  // What the preview shows once the document has been touched: the model
  // made back from the editor's text (EditorWidget._currentModel).
  final again = DocDeltaMap.deltadanModel(
    controller.document.toDelta(),
    korunanlar: mapped.korunanlar,
    sayfa: page,
    metadata: model.metadata,
    styles: model.styles,
    pageRegions: model.pageRegions,
  );
  final edited = await _pdfLetters(tester, again, area, page);
  controller.dispose();
  tester.view.reset();
  return {
    'pdfPages': pdfPages,
    'editorPages': lastPage + 1,
    'area': [area.top, area.bottom, width],
    'tables': mapped.korunanlar.length,
    'pdf': pdf,
    'pdfEditedPages': edited.pages,
    'pdfEdited': edited.letters,
    'editor': editor,
    'lines': lines,
  };
}

Future<({List<List<Object>> letters, int pages})> _pdfLetters(
  WidgetTester tester,
  DocModel model,
  ({double top, double bottom}) area,
  DocPageProperties page,
) async {
  // The preview: the PDF, read back with PDFium as the app reads it.
  final bytes = (await tester.runAsync(
    () => PdfService.modelToPdfBytes(model),
  ))!;
  final pdf = <List<Object>>[];
  var pdfPages = 0;
  await tester.runAsync(() async {
    final document = await PdfDocument.openData(bytes);
    try {
      pdfPages = document.pages.length;
      for (final (n, p) in document.pages.indexed) {
        final text = await p.loadText();
        if (text == null) continue;
        for (var c = 0; c < text.fullText.length; c++) {
          final ch = text.fullText[c];
          if (ch.trim().isEmpty) continue;
          final r = text.charRects[c];
          final top = p.height - r.top;
          final bottom = p.height - r.bottom;
          // The body only: the header, footer and page numbers are drawn in
          // the margins.
          if (bottom < area.top - 1 || top > p.height - area.bottom + 1) {
            continue;
          }
          pdf.add([
            ch,
            n,
            _round(r.left - page.marginLeft),
            _round(top - area.top),
            _round(bottom - area.top),
          ]);
        }
      }
    } finally {
      await document.dispose();
    }
  });

  return (letters: pdf, pages: pdfPages);
}

final _shot = GlobalKey();

double _round(double v) => (v * 10).roundToDouble() / 10;
