import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evrak_convert/models/document_model.dart';
import 'package:evrak_convert/services/fonts/document_fonts.dart';

import 'support/layout_parity.dart';

/// The editor breaks a paragraph's rows where the preview's page does, in
/// the cases measured apart on 882 real UDF files
/// (test/layout_parity_dump_test.dart):
///
/// * a row the page keeps whole because it fits the width rounded up to a
///   whole point, a fraction past the edge — the editor put its last letter
///   on a row of its own;
/// * a carriage return inside a paragraph ("31/01/2025\r tarihli"), which
///   the page draws as nothing and the editor drew a space and a half wide;
/// * a justified list item, whose rows the editor left to Flutter;
/// * the spaces that end a row, which the editor counted as the row's own,
///   so a justified row stopped a space short of the edge and a centred one
///   sat half a space to the left.
void main() {
  const filler =
      'Davacı vekili tarafından mahkemenize sunulan dilekçede belirtilen '
      'hususlar ile dosyaya ibraz edilen belgeler birlikte değerlendirildiğinde '
      'tedbir harcının tamamlandığı ve tensip zaptında verilen kesin sürenin '
      'süresi içinde yerine getirildiği anlaşılmakla gereğinin yapılmasını '
      'saygılarımızla arz ve talep ederiz.';

  /// [indent]: where the text starts, left of which the page draws a list's
  /// number as letters and the editor draws it beside the text.
  Future<void> sameRows(
    WidgetTester tester,
    DocModel model, {
    double indent = 0,
  }) async {
    await prepareParity(tester);
    final measured = await measureParity(tester, model);
    final pdf = [
      for (final l in measured['pdf']! as List<List<Object>>)
        if ((l[2] as double) >= indent - .5) l,
    ];
    final editor = measured['editor']! as List<List<Object>>;
    expect(
      [for (final l in editor) l[0]].join(),
      [for (final l in pdf) l[0]].join(),
      reason: 'aynı harfler',
    );
    String rowsOf(List<List<Object>> letters, double Function(List<Object>) y) {
      final rows = <String>[];
      double? last;
      for (final l in letters) {
        final at = y(l) + 1000 * (l[1] as int);
        if (last == null || (at - last).abs() > 4) rows.add('');
        rows.last += l[0] as String;
        last = at;
      }
      return rows.join('|');
    }

    // A row of the page: letters on one baseline; of the editor: letters
    // whose caret starts at one height.
    expect(
      rowsOf(editor, (l) => l[3] as double),
      rowsOf(pdf, (l) => l[4] as double),
    );
    // And each row starts and ends where the page's does: a justified row
    // reaches the edge, a centred one sits in the middle. Two points take in
    // where a letter's ink starts, which the page reports, against where
    // its box does, which the editor's caret is at.
    for (var i = 0; i < pdf.length; i++) {
      final ends =
          i == 0 ||
          i == pdf.length - 1 ||
          (editor[i][3] as double) != (editor[i - 1][3] as double) ||
          (editor[i][3] as double) != (editor[i + 1][3] as double);
      if (!ends) continue;
      expect(
        editor[i][2] as double,
        closeTo(pdf[i][2] as double, 2),
        reason: '$i. harf "${pdf[i][0]}"',
      );
    }
  }

  testWidgets('a row a fraction past the edge stays whole', (tester) async {
    const text = 'Gereğinin yapılmasını saygılarımızla arz ve talep ederiz';
    await tester.runAsync(
      () => DocumentFonts.loadEditorFamilies(['Times New Roman']),
    );
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: DocumentFonts.family('Times New Roman'),
          fontSize: 12,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final wide = painter.width;
    painter.dispose();
    // Narrower than the row by a fraction of a point, wider than it rounded
    // up to a whole point.
    final width = wide.floorToDouble() + .05 < wide - .1
        ? wide.floorToDouble() + .05
        : wide - .5;
    expect(width.ceilToDouble(), greaterThan(wide));
    const left = 70.0;
    await sameRows(
      tester,
      DocModel(
        pageProperties: DocPageProperties(
          marginLeft: left,
          marginRight: DocPageProperties.a4Width - left - width,
        ),
        metadata: const {'formatId': '1.8'},
        blocks: [DocBlock(plainText: text)],
      ),
    );
  });

  testWidgets('a carriage return inside a paragraph takes no room', (
    tester,
  ) async {
    await sameRows(
      tester,
      DocModel(
        metadata: const {'formatId': '1.8'},
        blocks: [
          DocBlock(
            // Each return a space and a half wide in the editor, a row
            // of them a word or two.
            plainText:
                '\t\t31/01/2025\r tarihli\r tensip\r zaptının\r 12.\r '
                'maddesinde\r tarafımızdan\r tedbir\r harcının\r $filler',
            alignment: DocAlignment.justify,
            rightIndent: 18,
          ),
        ],
      ),
    );
  });

  testWidgets('justified and centred rows sit where the page sets them', (
    tester,
  ) async {
    await sameRows(
      tester,
      DocModel(
        metadata: const {'formatId': '1.8'},
        blocks: [
          for (final align in [DocAlignment.justify, DocAlignment.center])
            DocBlock(plainText: filler, alignment: align),
        ],
      ),
    );
  });

  testWidgets('a justified list item breaks where the page breaks it', (
    tester,
  ) async {
    await sameRows(
      tester,
      DocModel(
        metadata: const {'formatId': '1.8'},
        blocks: [
          for (final type in [DocListType.ordered, DocListType.unordered])
            DocBlock(
              // Spaces in threes, as filings are typed: UYAP keeps a word on
              // a row only if the spaces after it fit as well, Flutter lets
              // them hang past the edge.
              plainText: '$filler $filler'.replaceAll(' ', '   '),
              alignment: DocAlignment.justify,
              listType: type,
              listLevel: 1,
              listId: 1,
              leftIndent: 25,
            ),
        ],
      ),
      indent: 25,
    );
  });
}
