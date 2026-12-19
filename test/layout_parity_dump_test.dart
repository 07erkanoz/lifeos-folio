import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evrak_convert/services/udf/udf_reader.dart';

import 'support/layout_parity.dart';

/// Where every letter of a document is drawn, in the editor and on the
/// preview's page, written out for tool/layout_parity.py to compare.
///
/// Runs only when FOLIO_PARITY_LIST names a file of UDF paths, one a line;
/// FOLIO_PARITY_OUT is the folder the JSON goes to, and FOLIO_PARITY_PNG,
/// if set, one for a picture of each editor. Real documents stay on the
/// machine: nothing is kept in the repository.
void main() {
  final list = Platform.environment['FOLIO_PARITY_LIST'];
  final out = Platform.environment['FOLIO_PARITY_OUT'];
  final png = Platform.environment['FOLIO_PARITY_PNG'];
  if (list == null || out == null) return;

  testWidgets('editor and preview, letter by letter', (tester) async {
    final paths = File(list).readAsLinesSync().where((l) => l.isNotEmpty);
    await prepareParity(tester);
    var i = 0;
    for (final path in paths) {
      final name = (i++).toString().padLeft(4, '0');
      final target = File('$out/$name.json');
      if (target.existsSync()) continue;
      try {
        final model = UdfReader.readBytes(File(path).readAsBytesSync());
        final result = model == null
            ? {'error': 'okunamadı'}
            : await measureParity(
                tester,
                model,
                png: png == null ? null : '$png/$name.png',
              );
        target.writeAsStringSync(jsonEncode({'path': path, ...result}));
      } catch (e) {
        target.writeAsStringSync(jsonEncode({'path': path, 'error': '$e'}));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      tester.takeException();
    }
  }, timeout: Timeout.none);
}
