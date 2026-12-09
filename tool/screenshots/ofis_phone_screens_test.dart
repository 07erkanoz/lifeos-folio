// Pictures of LifeOS Ofis on a phone (docs/design/ofis-mobil-taslak.png),
// drawn with the app's real fonts, for checking them by eye. Not part of
// the test suite:
//
//   flutter test tool/screenshots/ofis_phone_screens_test.dart
//
// Pictures land in tool/screenshots/out/.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:evrak_convert/l10n/gen/app_localizations.dart';
import 'package:evrak_convert/models/evrak_file.dart';
import 'package:evrak_convert/ofis_app.dart';
import 'package:evrak_convert/services/platform/app_edition.dart';
import 'package:evrak_convert/services/platform/app_language.dart';
import 'package:evrak_convert/ui/ofis/ofis_phone.dart';
import 'package:evrak_convert/ui/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

const pixelRatio = 2.0;
const outDir = 'tool/screenshots/out';
final _frame = GlobalKey();

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final file in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
      );
    }
    await loader.load();
  }

  for (final name in ['FlutterTest', 'Ahem', 'Inter']) {
    await family(name, [
      for (final cut in ['Regular', 'Medium', 'SemiBold', 'Bold'])
        'fonts/ui/Inter-$cut.ttf',
    ]);
  }
  await family('Lora', ['fonts/Lora-Variable.ttf']);
  final flutter = File(Platform.resolvedExecutable).parent.parent.parent.parent;
  final material = '${flutter.path}/artifacts/material_fonts';
  await family('MaterialIcons', ['$material/MaterialIcons-Regular.otf']);
}

Future<void> _shot(WidgetTester tester, String name) async {
  debugDisableShadows = false;
  // ignore: unawaited_futures
  tester.binding.reassembleApplication();
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  final boundary =
      _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  final out = File('$outDir/$name.png');
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(bytes!);
  debugDisableShadows = true;
  await tester.pump();
}

Widget _app(Widget home) => RepaintBoundary(
  key: _frame,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    locale: const Locale('tr'),
    supportedLocales: AppLanguage.supported,
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      FlutterQuillLocalizations.delegate,
      AppLocalizations.delegate,
    ],
    home: home,
  ),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844) * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(_loadFonts);
  setUp(() {
    AppEdition.current = AppEdition.ofis;
    AppLanguage.instance.chosen = const Locale('tr');
  });

  final recent = [
    EvrakFile.fromPath('/İndirilenler/Kira Sözleşmesi Taslağı.docx'),
    EvrakFile.fromPath('/WhatsApp/Teklif - Ekim 2026.pdf'),
    EvrakFile.fromPath('/Belgeler/Dilekçe.udf'),
    EvrakFile.fromPath('/E-posta/Fatura_2026_11.pdf'),
    EvrakFile.fromPath('/Belgeler/Toplantı notları.txt'),
  ];

  Widget home() => OfisPhoneHome(
    recent: recent,
    onOpen: () {},
    onNew: () {},
    onOpenFile: (_) {},
    onForget: (_) {},
    onShare: (_) {},
    onTools: () {},
    onMakePdf: () {},
    onSettings: () {},
    onScan: () {},
    onLive: () {},
  );

  testWidgets('ofis telefon anasayfa', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(home()));
    await _shot(tester, 'ofis-telefon-1-anasayfa');
  });

  testWidgets('ofis telefon yeni belge', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(Builder(builder: (context) => home())));
    final context = tester.element(find.byType(OfisPhoneHome));
    // ignore: unawaited_futures
    showOfisNewSheet(context);
    await tester.pumpAndSettle();
    await _shot(tester, 'ofis-telefon-6-yeni');
  });

  testWidgets('ofis telefon araçlar', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(
        OfisToolsPage(
          path: '/WhatsApp/Teklif - Ekim 2026.pdf',
          ready: const {
            OfisTool.merge,
            OfisTool.split,
            OfisTool.pages,
            OfisTool.toPdf,
          },
          onTool: (_) {},
        ),
      ),
    );
    await _shot(tester, 'ofis-telefon-5-araclar');
  });

  testWidgets('ofis telefon önizleme', (tester) async {
    _phone(tester);
    final dir = Directory.systemTemp.createTempSync('ofis_shot');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/Toplantı notları.txt')
      ..writeAsStringSync(
        'Toplantı notları\n\n'
        '1. Kira sözleşmesinin taslağı perşembeye kadar gönderilecek.\n'
        '2. Teklifteki fiyatlar Ocak ayında yeniden konuşulacak.\n'
        '3. Faturalar ay sonunda topluca kesilecek.\n',
      );
    await tester.pumpWidget(
      RepaintBoundary(key: _frame, child: OfisApp(path: file.path)),
    );
    await tester.pump();
    await _shot(tester, 'ofis-telefon-2-onizleme');
  });
}
