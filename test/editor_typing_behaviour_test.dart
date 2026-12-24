import 'dart:io';

import 'package:evrak_convert/models/document_model.dart';
import 'package:evrak_convert/models/evrak_file.dart';
import 'package:evrak_convert/services/editor/document_history.dart';
import 'package:evrak_convert/services/udf/udf_writer.dart';
import 'package:evrak_convert/ui/widgets/editor_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the keys and the mouse do in the editor of a filing, where Quill did
/// something else than Word and UYAP do. The keys are pressed and the letters
/// sent as the platform sends them.
void main() {
  late QuillController c;

  Future<void> open(WidgetTester t, List<DocBlock> blocks) async {
    t.view.physicalSize = const Size(1400, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = (await t.runAsync(
      () => Directory.systemTemp.createTemp('editor-typing-'),
    ))!;
    DocumentHistory.instance = DocumentHistory(
      directory: Directory('${dir.path}/history'),
    );
    final file = File('${dir.path}/belge.udf');
    await t.runAsync(
      () => file.writeAsBytes(UdfWriter.writeBytes(DocModel(blocks: blocks))),
    );
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        home: Scaffold(
          body: EditorWidget(
            initialFilePath: file.path,
            initialFormat: EvrakFormat.udf,
          ),
        ),
      ),
    );
    for (var i = 0; i < 400 && find.byType(QuillEditor).evaluate().isEmpty;) {
      i++;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    // The fonts asked for arrive, and the editor is laid out with them.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await t.pump(const Duration(milliseconds: 50));
    c = t.widget<QuillEditor>(find.byType(QuillEditor).first).controller;
  }

  /// A paragraph in 14 pt Arial, not the editor's own font.
  DocBlock p(
    String text, {
    double first = 0,
    double left = 0,
    double size = 14,
    bool bold = false,
    DocAlignment align = DocAlignment.justify,
    String? style,
    int list = 0,
  }) => DocBlock(
    plainText: text,
    alignment: align,
    firstLineIndent: first,
    leftIndent: list > 0 ? 25.0 * list : left,
    styleName: style,
    type: list > 0 ? DocBlockType.listItem : DocBlockType.paragraph,
    listType: list > 0 ? DocListType.ordered : DocListType.none,
    listLevel: list,
    listId: list > 0 ? 1 : 0,
    spans: [
      if (text.isNotEmpty)
        DocSpan(
          startOffset: 0,
          length: text.length,
          fontSize: size,
          fontFamily: 'Arial',
          bold: bold,
        ),
    ],
  );

  DocBlock table() => DocBlock(
    type: DocBlockType.table,
    plainText: '',
    table: DocTable(
      rows: [
        for (var i = 0; i < 2; i++)
          DocTableRow(
            cells: [
              for (var j = 0; j < 2; j++) DocTableCell(blocks: [p('h$i$j')]),
            ],
          ),
      ],
    ),
  );

  Future<void> at(WidgetTester t, int base, [int? extent]) async {
    c.updateSelection(
      TextSelection(baseOffset: base, extentOffset: extent ?? base),
      ChangeSource.local,
    );
    await t.pump();
  }

  Future<void> type(WidgetTester t, String text, {int pace = 0}) async {
    for (final letter in text.split('')) {
      final value = c.plainTextEditingValue;
      final s = value.selection;
      t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: value.text.replaceRange(s.start, s.end, letter),
          selection: TextSelection.collapsed(offset: s.start + letter.length),
        ),
      );
      if (pace > 0) {
        await t.runAsync(
          () => Future<void>.delayed(Duration(milliseconds: pace)),
        );
      }
      await t.pump();
    }
  }

  /// Long enough for the next change to be a step of its own to undo.
  Future<void> rest(WidgetTester t) =>
      t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));

  Future<void> key(
    WidgetTester t,
    LogicalKeyboardKey k, {
    bool ctrl = false,
    bool shift = false,
  }) async {
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
  }

  String text() => c.document.toPlainText();

  /// The attributes of the line [n], and of the letter at [offset].
  Map<String, Attribute> line(int n) {
    final start = text()
        .split('\n')
        .take(n)
        .fold(0, (i, l) => i + l.length + 1);
    return c.document.collectStyle(start, 0).attributes;
  }

  Object? look(int offset, String name) =>
      c.document.collectStyle(offset, 1).attributes[name]?.value;

  void on(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        try {
          await body(t);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 2));
      }, skip: !Platform.isLinux && !Platform.isWindows);

  group('Enter', () {
    on('opens a line each time and keeps the paragraph', (t) async {
      await open(t, [p('Paragraf', first: 35, left: 36), p('Sonraki')]);
      await at(t, 8);
      await type(t, '\n\n\nyeni');
      expect(text(), 'Paragraf\n\n\nyeni\nSonraki\n');
      for (final n in [1, 2, 3]) {
        expect(line(n)['align']?.value, 'justify', reason: 'line $n');
        expect(line(n)['indent']?.value, 1, reason: 'line $n');
      }
      expect(look(11, 'font'), 'Arial');
    });

    on('on an empty item ends the list; under another, goes up', (t) async {
      await open(t, [p('Bir', list: 1), p('İki', list: 2)]);
      await at(t, 7);
      await type(t, '\n');
      expect(line(2)['list']?.value, 'ordered');
      await type(t, '\n');
      expect(line(2)['indent']?.value, 1);
      expect(line(2)['list']?.value, 'ordered');
      await type(t, '\n');
      expect(line(2)['list'], isNull);
      expect(line(2)['indent'], isNull);
      expect(line(2)['align']?.value, 'justify');
      expect(text(), 'Bir\nİki\n\n');
    });

    on('after a heading writes text, in its font', (t) async {
      await open(t, [
        p('AÇIKLAMALAR', style: 'Başlık 1', bold: true, size: 16),
      ]);
      await at(t, 11);
      await type(t, '\nmetin');
      expect(line(1)['header'], isNull);
      expect(look(12, 'bold'), isNull);
      expect(look(12, 'size'), isNull);
      expect(look(12, 'font'), 'Arial');
      expect(look(14, 'bold'), isNull);
    });
  });

  group('undo', () {
    on('takes back what was typed in one go, and the caret with it', (t) async {
      await open(t, [p('Başlangıç'), p('Son paragraf')]);
      await at(t, 9);
      await type(t, ' davacı vekili', pace: 60);
      c.undo();
      expect(text(), 'Başlangıç\nSon paragraf\n');
      expect(c.selection, const TextSelection.collapsed(offset: 9));
      c.redo();
      expect(text(), 'Başlangıç davacı vekili\nSon paragraf\n');
      expect(c.selection.baseOffset, 23);
    });

    on('of a look leaves the selection where it was', (t) async {
      await open(t, [p('Birinci paragraf burada.'), p('İkinci')]);
      await at(t, 3);
      await key(t, LogicalKeyboardKey.keyE, ctrl: true);
      c.undo();
      expect(c.selection, const TextSelection.collapsed(offset: 3));
      expect(line(0)['align']?.value, 'justify');
      await rest(t);
      await at(t, 8, 16);
      await key(t, LogicalKeyboardKey.keyB, ctrl: true);
      c.undo();
      expect((c.selection.start, c.selection.end), (8, 16));
    });

    on('of bold typing takes one step', (t) async {
      await open(t, [p('Metin')]);
      await at(t, 5);
      await key(t, LogicalKeyboardKey.keyB, ctrl: true);
      await type(t, ' kalın yazı', pace: 60);
      expect(look(8, 'bold'), true);
      c.undo();
      expect(text(), 'Metin\n');
    });
  });

  group('Tab', () {
    on('indents whole paragraphs, and Shift+Tab takes it back', (t) async {
      await open(t, [p('Birinci'), p('İkinci'), p('Üçüncü')]);
      await at(t, 3, 11);
      await key(t, LogicalKeyboardKey.tab);
      expect(text(), 'Birinci\nİkinci\nÜçüncü\n');
      expect(
        [for (var i = 0; i < 3; i++) line(i)['indent']?.value],
        [1, 1, null],
      );
      await key(t, LogicalKeyboardKey.tab, shift: true);
      expect(line(0)['indent'], isNull);
      expect(line(1)['indent'], isNull);
      await at(t, 2);
      await key(t, LogicalKeyboardKey.tab, shift: true);
      expect(text(), 'Birinci\nİkinci\nÜçüncü\n');
    });

    on('takes the place of part of a line; held, goes on', (t) async {
      await open(t, [p('Birinci paragraf')]);
      await at(t, 7, 8);
      await key(t, LogicalKeyboardKey.tab);
      expect(text(), 'Birinci\tparagraf\n');
      await at(t, 0);
      await t.sendKeyDownEvent(LogicalKeyboardKey.tab);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.tab);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.tab);
      await t.sendKeyUpEvent(LogicalKeyboardKey.tab);
      expect(text(), '\t\t\tBirinci\tparagraf\n');
    });

    on('in a table goes from cell to cell, and adds a row at the end', (
      t,
    ) async {
      await open(t, [p('Önce'), table(), p('Sonra')]);
      final cells = find.byType(QuillEditor);
      QuillEditor cell(int i) => t.widget<QuillEditor>(cells.at(i + 1));
      int focused() => [
        for (var i = 0; i < cells.evaluate().length - 1; i++)
          cell(i).focusNode.hasFocus,
      ].indexOf(true);
      expect(cells.evaluate().length, 5);
      cell(0).focusNode.requestFocus();
      await t.pump();
      await key(t, LogicalKeyboardKey.tab);
      expect(focused(), 1);
      expect(cell(0).controller.document.toPlainText(), 'h00\n');
      await key(t, LogicalKeyboardKey.tab, shift: true);
      expect(focused(), 0);
      for (var i = 0; i < 4; i++) {
        await key(t, LogicalKeyboardKey.tab);
        await t.pump();
      }
      expect(cells.evaluate().length, 7);
      expect(focused(), 4);
    });
  });

  group('the caret', () {
    on('Page Down and Page Up move it a screen, the page with it', (t) async {
      await open(t, [for (var i = 0; i < 150; i++) p('Satır $i')]);
      int row() =>
          '\n'.allMatches(text().substring(0, c.selection.extentOffset)).length;
      double y() {
        final r = t.allRenderObjects.whereType<RenderEditor>().first;
        return r
            .localToGlobal(
              r
                  .getLocalRectForCaret(
                    TextPosition(offset: c.selection.extentOffset),
                  )
                  .topLeft,
            )
            .dy;
      }

      await at(t, 0);
      await key(t, LogicalKeyboardKey.pageDown);
      await t.pump(const Duration(milliseconds: 300));
      final first = row();
      expect(first, greaterThan(15));
      expect(y(), inInclusiveRange(0, 1000));
      await key(t, LogicalKeyboardKey.pageDown);
      await t.pump(const Duration(milliseconds: 300));
      expect(row(), greaterThan(first + 15));
      expect(y(), inInclusiveRange(0, 1000));
      await key(t, LogicalKeyboardKey.pageUp);
      await t.pump(const Duration(milliseconds: 300));
      expect(row(), closeTo(first, 2));
      expect(t.takeException(), isNull);
    });

    on('keeps its column past a short line, up and down', (t) async {
      const long = 'Uzun bir satır burada duruyor';
      await open(t, [
        for (final s in [long, 'Kısa', long]) p(s, align: DocAlignment.left),
      ]);
      await at(t, 20);
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(c.selection.extentOffset, long.length + 1 + 4);
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(c.selection.extentOffset, long.length + 1 + 5 + 20);
      await key(t, LogicalKeyboardKey.arrowUp);
      await key(t, LogicalKeyboardKey.arrowUp);
      expect(c.selection.extentOffset, 20);
    });

    on('goes past a table, down and up', (t) async {
      await open(t, [p('Önce'), table(), p('Sonra')]);
      await at(t, 2);
      for (var i = 0; i < 2; i++) {
        await key(t, LogicalKeyboardKey.arrowDown);
      }
      expect(c.selection.extentOffset, inInclusiveRange(7, 12));
      for (var i = 0; i < 2; i++) {
        await key(t, LogicalKeyboardKey.arrowUp);
      }
      expect(c.selection.extentOffset, inInclusiveRange(0, 4));
    });

    on('Ctrl with the arrows goes by paragraphs and words', (t) async {
      await open(t, [p('Birinci satır'), p('İkinci satır'), p('Üç')]);
      await at(t, 3);
      final to = <int>[];
      for (final (k, shift) in [
        (LogicalKeyboardKey.arrowDown, false),
        (LogicalKeyboardKey.arrowDown, false),
        (LogicalKeyboardKey.arrowUp, false),
        (LogicalKeyboardKey.arrowDown, true),
      ]) {
        await key(t, k, ctrl: true, shift: shift);
        to.add(c.selection.extentOffset);
      }
      expect(to, [14, 27, 14, 27]);
      expect(c.selection.baseOffset, 14);
      // At the end of the document there is nowhere further to go.
      await key(t, LogicalKeyboardKey.end, ctrl: true);
      await key(t, LogicalKeyboardKey.arrowRight, ctrl: true);
      expect(c.selection.extentOffset, text().length - 1);
      await key(t, LogicalKeyboardKey.delete, ctrl: true);
      expect(text(), 'Birinci satır\nİkinci satır\nÜç\n');
    });
  });

  group('text', () {
    on('typed over the whole document keeps its font', (t) async {
      for (final gone in [
        LogicalKeyboardKey.delete,
        LogicalKeyboardKey.backspace,
      ]) {
        await open(t, [p('Birinci paragraf'), p('İkinci')]);
        await key(t, LogicalKeyboardKey.keyA, ctrl: true);
        await key(t, gone);
        await type(t, 'ab');
        expect(text(), 'ab\n');
        for (final i in [0, 1]) {
          expect(look(i, 'font'), 'Arial', reason: '$gone, letter $i');
        }
        final letters = c.document.toDelta().toList().first.attributes!;
        expect(letters.keys, unorderedEquals(['font', 'size']));
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      }
    });

    on('beside a table goes to a line of its own', (t) async {
      await open(t, [p('Önce'), table(), p('Sonra')]);
      const o = '\uFFFC';
      await at(t, 6);
      await type(t, 'ab');
      expect(text(), 'Önce\n$o\nab\nSonra\n');
      expect(look(7, 'font'), 'Arial');
      c.undo();
      await t.pump();
      expect(text(), 'Önce\n$o\nSonra\n');
      await at(t, 5);
      await type(t, 'ab');
      expect(text(), 'Önce\nab\n$o\nSonra\n');
      await at(t, 9);
      await type(t, '\n');
      expect(text(), 'Önce\nab\n$o\n\nSonra\n');
    });

    on('is not drawn up onto a table by Backspace or Delete', (t) async {
      await open(t, [p('Önce'), table(), p('Sonra'), p('Bitti')]);
      final before = text();
      await at(t, 7);
      await key(t, LogicalKeyboardKey.backspace);
      expect(text(), before);
      await at(t, 4);
      await key(t, LogicalKeyboardKey.delete);
      expect(text(), before);
      expect(line(2)['align']?.value, 'justify');
      // An empty line beside it goes.
      await at(t, 4);
      await type(t, '\n');
      await key(t, LogicalKeyboardKey.delete);
      expect(text(), before);
      // Part of the text before it, up to the table.
      await at(t, 2, 5);
      await key(t, LogicalKeyboardKey.delete);
      expect(text(), before.replaceFirst('Önce', 'Ön'));
    });

    on('of an item leaves the list at Backspace', (t) async {
      await open(t, [p('Bir', list: 1), p('İki', list: 1)]);
      await at(t, 4);
      await key(t, LogicalKeyboardKey.backspace);
      expect(text(), 'Bir\nİki\n');
      expect(line(1)['list'], isNull);
      expect(line(0)['list']?.value, 'ordered');
      await key(t, LogicalKeyboardKey.backspace);
      expect(text(), 'Birİki\n');
    });
  });

  on('Ctrl+M indents only the paragraphs selected', (t) async {
    await open(t, [p('Birinci paragraf uzunca'), p('İkinci'), p('Üçüncü')]);
    await at(t, 10, 20);
    await key(t, LogicalKeyboardKey.keyM, ctrl: true);
    expect(
      [for (var i = 0; i < 3; i++) line(i)['indent']?.value],
      [1, null, null],
    );
  });

  on('no key gives a paragraph what a document cannot keep', (t) async {
    await open(t, [p('Birinci paragraf')]);
    await at(t, 0, 7);
    final before = c.document.toDelta();
    for (final (k, shift) in [
      (LogicalKeyboardKey.backquote, false),
      (LogicalKeyboardKey.keyB, true),
      (LogicalKeyboardKey.keyC, true),
      (LogicalKeyboardKey.keyG, false),
      (LogicalKeyboardKey.digit4, false),
      (LogicalKeyboardKey.digit5, false),
      (LogicalKeyboardKey.digit6, false),
    ]) {
      await key(t, k, ctrl: true, shift: shift);
      expect(c.document.toDelta(), before, reason: '$k');
    }
  });

  group('the mouse', () {
    late RenderEditor r;
    Offset spot(int offset) {
      final caret = r.getLocalRectForCaret(TextPosition(offset: offset));
      return r.localToGlobal(caret.center);
    }

    Future<void> click(WidgetTester t, int offset) async {
      final g = await t.startGesture(
        spot(offset),
        kind: PointerDeviceKind.mouse,
      );
      await t.pump(const Duration(milliseconds: 30));
      await g.up();
      await t.pump(const Duration(milliseconds: 60));
    }

    Future<void> drag(WidgetTester t, int from, List<int> through) async {
      final g = await t.startGesture(spot(from), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 20));
      for (final o in through) {
        await g.moveTo(spot(o));
        await t.pump(const Duration(milliseconds: 60));
      }
      await g.up();
      await t.pump(const Duration(milliseconds: 60));
    }

    Future<void> start(WidgetTester t) async {
      await open(t, [
        p('Birinci paragraf burada', align: DocAlignment.left),
        p('Son satır', align: DocAlignment.left),
      ]);
      r = t.allRenderObjects.whereType<RenderEditor>().first;
    }

    (int, int) range() => (c.selection.baseOffset, c.selection.extentOffset);
    const apart = Duration(seconds: 1);

    on('selects a word, a paragraph, then puts the caret', (t) async {
      await start(t);
      await click(t, 11);
      expect(range(), (11, 11));
      await click(t, 11);
      expect(range(), (8, 16));
      await click(t, 11);
      expect(range(), (0, 23));
      await t.pump(apart);
      await click(t, 5);
      expect(range(), (5, 5));
      await t.pump(apart);
    });

    on('selects by words after a double click, and the next click counts', (
      t,
    ) async {
      await start(t);
      await click(t, 3);
      await drag(t, 3, [6, 12]);
      expect(range(), (0, 16));
      await t.pump(apart);
      await click(t, 20);
      expect(range(), (20, 20));
      await t.pump(apart);
      // The first click long past, a drag is by letters again.
      await drag(t, 20, [22, 23]);
      expect(range(), (20, 23));
      await t.pump(apart);
    });

    on('drags from where it began, back over it too', (t) async {
      await start(t);
      await drag(t, 12, [16, 18]);
      expect(range(), (12, 18));
      // The mouse's own: no menu over what it selected.
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      await t.pump(apart);
      await drag(t, 12, [16, 18, 12]);
      expect(range(), (12, 12));
      await t.pump(apart);
      await drag(t, 12, [8, 4]);
      expect(range(), (12, 4));
      await key(t, LogicalKeyboardKey.arrowLeft, shift: true);
      expect(range(), (12, 3));
    });

    on('held below the window, goes on selecting', (t) async {
      await open(t, [for (var i = 0; i < 150; i++) p('Satır $i')]);
      r = t.allRenderObjects.whereType<RenderEditor>().first;
      final g = await t.startGesture(spot(3), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 20));
      for (final y in [600.0, 990.0]) {
        await g.moveTo(Offset(420, y));
        await t.pump(const Duration(milliseconds: 60));
      }
      final first = c.selection.extentOffset;
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(c.selection.baseOffset, 3);
      expect(c.selection.extentOffset, greaterThan(first + 100));
      await g.up();
      final last = c.selection.extentOffset;
      await t.pump(apart);
      expect(c.selection.extentOffset, last);
    });

    on('Shift+click selects from the caret', (t) async {
      await start(t);
      await click(t, 3);
      await t.pump(apart);
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.arrowRight);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(t, 20);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(range(), (5, 20));
      await t.pump(apart);
    });
  });
}
