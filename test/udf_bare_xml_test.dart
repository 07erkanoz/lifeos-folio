import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/models/evrak_file.dart';
import 'package:evrak_convert/services/convert/converter_service.dart';
import 'package:evrak_convert/services/udf/udf_reader.dart';

/// UYAP's templates and portal forms are sometimes saved as the bare
/// content.xml under a .udf name, not zipped. Folio took them for broken:
/// "Önizleme açılamadı: FormatException: Belge okunamadı veya bozuk."
void main() {
  // A made-up form in the portal's shape: plain text, a field filled from
  // <data>, and a two-cell table.
  const text =
      'SÖZLEŞME\nTaraf: firmaUnvan şirketidir.\nTutar\n150 TL\nfirmaAdres\n';
  const xml =
      '''<?xml version="1.0" encoding="UTF-8" ?> 

<template format_id="1.8" >
<content><![CDATA[$text]]></content><properties><pageFormat mediaSizeName="1" leftMargin="42.5" rightMargin="42.5" topMargin="42.5" bottomMargin="42.5" paperOrientation="1" headerFOffset="20.0" footerFOffset="20.0" /></properties>
<elements resolver="hvl-default" >
<paragraph Alignment="1"><content bold="true" family="Arial" size="11" startOffset="0" length="9" /></paragraph><paragraph Alignment="3"><content family="Arial" size="11" startOffset="9" length="7" /><field family="Arial" size="11" fieldName="firmaUnvan" fieldType="1" isList="false" isErasable="true" startOffset="16" length="10" /><content family="Arial" size="11" startOffset="26" length="13" /></paragraph><table tableName="Tablo1" columnCount="2" columnSpans="100,100" border="borderCell"><row rowName="row1" rowType="dataRow"><cell><paragraph><content family="Arial" size="11" startOffset="39" length="6" /></paragraph></cell><cell><paragraph><content family="Arial" size="11" startOffset="45" length="7" /></paragraph></cell></row></table><paragraph><field family="Arial" size="11" fieldName="firmaAdres" fieldType="1" startOffset="52" length="10" /><content startOffset="62" length="1" /></paragraph>
</elements>
<styles><style name="hvl-default" family="Times New Roman" size="12" description="Gövde" /></styles>
<data><firmaUnvan>ÖRNEK TİCARET LİMİTED</firmaUnvan><TabloXb><rowXb rowType="dataRow" rowName="row1"><firmaAdres>ÖRNEK MAH. 1 SK. NO:1</firmaAdres></rowXb></TabloXb></data></template>
''';

  List<int> zipped(List<int> content) => ZipEncoder().encode(
    Archive()..addFile(ArchiveFile('content.xml', content.length, content)),
  );

  String plain(List<int> bytes) => UdfReader.readBytes(bytes)!.toPlainText();

  test('bare XML reads as the zipped one does', () {
    final bare = utf8.encode(xml);
    expect(UdfReader.readBytes(bare), isNotNull);
    expect(plain(bare), plain(zipped(bare)));
    expect(plain(bare), contains('SÖZLEŞME'));
    expect(plain(bare), contains('Tutar | 150 TL'));
    // The field shows the value the form was filled with, not its name.
    expect(plain(bare), contains('ÖRNEK TİCARET LİMİTED şirketidir'));
    // A value kept under a table's row in <data> fills its blank too.
    expect(plain(bare), contains('ÖRNEK MAH. 1 SK. NO:1'));
    expect(plain(bare), isNot(contains('firmaAdres')));
  });

  test('with a byte-order mark too', () {
    final bom = [0xEF, 0xBB, 0xBF, ...utf8.encode(xml)];
    expect(plain(bom), plain(zipped(utf8.encode(xml))));
  });

  test('what is neither zip nor XML is still unreadable', () {
    expect(UdfReader.readBytes(const []), isNull);
    expect(UdfReader.readBytes(utf8.encode('merhaba')), isNull);
    expect(UdfReader.readBytes(utf8.encode('<html><body/></html>')), isNull);
  });

  test('the preview and editor path opens a bare-XML .udf', () async {
    final dir = await Directory.systemTemp.createTemp('folio-bare-udf-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/basvuru sözlesmesi.udf');
    await file.writeAsString(xml);
    final model = await ConverterService.extractFileDocModel(
      file.path,
      EvrakFormat.udf,
    );
    expect(model, isNotNull);
  });
}
