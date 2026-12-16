import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/services/editor/lawyer_profile.dart';
import 'package:evrak_convert/services/platform/onboarding_store.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';
import 'package:evrak_convert/ui/agenda/mobile_connect.dart';
import 'package:evrak_convert/ui/widgets/onboarding_gate.dart';

class _Store extends OnboardingStore {
  OnboardingStatus status = const OnboardingStatus();
  @override
  Future<OnboardingStatus> load() async => status;
  @override
  Future<void> save({required bool completed}) async {
    status = OnboardingStatus(licenseAccepted: true, completed: completed);
  }
}

class _Library extends LibraryController {
  final added = <String>[];
  @override
  Future<void> initialize() async {
    ready = true;
  }

  @override
  Future<void> addPaths(List<String> paths, {bool recursive = true}) async {
    ready = true;
    added.addAll(paths);
  }
}

Future<void> _io(WidgetTester tester) async {
  // Pump async stages separately: transitions can start asset I/O on a new frame.
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 40));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    if (i > 2 &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() => rootBundle.evict('assets/legal/LICENSE.txt'));
  test('license and completion persist independently and malformed data is recoverable', () async {
    final dir = await Directory.systemTemp.createTemp('folio-onboard-');
    addTearDown(() => dir.delete(recursive: true));
    final store = OnboardingStore(path: '${dir.path}/setup.json');
    expect((await store.load()).licenseAccepted, isFalse);
    await store.save(completed: false);
    final deferred = await store.load();
    expect(deferred.licenseAccepted, isTrue);
    expect(deferred.completed, isFalse);
    await store.save(completed: true);
    expect((await store.load()).completed, isTrue);
    await File(store.path!).writeAsString('{bad');
    expect((await store.load()).licenseAccepted, isFalse);
  });
  testWidgets(
    'theme, required consent, folder selection and restart skip work',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('folio-onboard-ui-'),
      ))!;
      final store = _Store();
      final appearance = ThemeController(
        settingsPath: '${dir.path}/theme.json',
      );
      final library = _Library();
      var done = 0;
      final saved = <LawyerProfile>[];
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            library: library,
            appearance: appearance,
            store: store,
            status: const OnboardingStatus(),
            onDone: () => done++,
            pickFolder: () async => '/documents',
            loadProfile: () async => const LawyerProfile(),
            saveProfile: (p) async => saved.add(p),
          ),
        ),
      );
      await tester.runAsync(() => tester.tap(find.text('Siyah')));
      await tester.pump();
      expect(appearance.mode, ThemeMode.dark);
      await tester.runAsync(() => tester.tap(find.text('Başlayalım')));
      await _io(tester);
      final button = find.widgetWithText(FilledButton, 'Onayla ve devam et');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.runAsync(() => tester.tap(find.byType(CheckboxListTile)));
      await tester.pump();
      await tester.runAsync(() => tester.tap(button));
      await _io(tester);
      // The lawyer's profile: typed, kept, and on to the folders.
      expect(find.text('03 / AVUKAT PROFİLİ'), findsOneWidget);
      expect(find.text('UYAP Mobil ile doldur'), findsOneWidget);
      // A computer is offered its card and the web portal first.
      expect(find.text('E-imza kartımdan doldur'), findsOneWidget);
      expect(find.text('UYAP Web Portal ile doldur'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('E-imza kartımdan doldur')).dy,
        lessThan(tester.getTopLeft(find.text('UYAP Mobil ile doldur')).dy),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Ad soyad'),
        'Deniz Yılmaz',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Baro'), 'Antalya');
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('onboarding-profile-next'))),
      );
      await _io(tester);
      expect(saved.single.lawyer?.titled, 'Av. Deniz Yılmaz');
      expect(saved.single.lawyer?.barName, 'Antalya Barosu');
      expect(find.text('Klasör seç ve ekle'), findsOneWidget);
      expect((await tester.runAsync(store.load))!.licenseAccepted, isTrue);
      await tester.runAsync(() => tester.tap(find.text('Klasör seç ve ekle')));
      await _io(tester);
      expect(library.added, ['/documents']);
      await tester.runAsync(() => tester.tap(find.text('Folio’yu aç')));
      await _io(tester);
      expect(done, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingGate(
            library: library,
            appearance: appearance,
            store: store,
            child: const Text('Kütüphane hazır'),
          ),
        ),
      );
      await _io(tester);
      expect(find.text('Kütüphane hazır'), findsOneWidget);
      final restored = ThemeController(settingsPath: appearance.settingsPath);
      await tester.runAsync(restored.load);
      expect(restored.mode, ThemeMode.dark);
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      restored.dispose();
      library.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    },
  );
  testWidgets('a phone is offered its computer first, and the profile '
      'that comes from there is shown; no e-imza on a phone', (tester) async {
    phoneOverride = true;
    addTearDown(() => phoneOverride = null);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('folio-onboard-phone-'),
    ))!;
    final appearance = ThemeController(settingsPath: '${dir.path}/theme.json');
    final library = _Library();
    var paired = 0;
    var profile = const LawyerProfile();
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          library: library,
          appearance: appearance,
          store: _Store(),
          status: const OnboardingStatus(licenseAccepted: true),
          onDone: () {},
          loadProfile: () async => profile,
          saveProfile: (_) async {},
          pairDesktop: (_) async {
            paired++;
            profile = const LawyerProfile(
              lawyers: [Lawyer(name: 'Deniz Yılmaz', bar: 'Antalya Barosu')],
            );
            return true;
          },
        ),
      ),
    );
    await _io(tester);
    expect(find.text('Masaüstümdeki Folio’dan al'), findsOneWidget);
    expect(find.text('E-imza kartımdan doldur'), findsNothing);
    expect(find.text('UYAP Web Portal ile doldur'), findsNothing);
    expect(find.text('UYAP Mobil ile doldur'), findsOneWidget);
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('onboarding-pair'))),
    );
    await _io(tester);
    expect(paired, 1);
    expect(find.text('Masaüstünüzden alındı'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Ad soyad'))
          .controller!
          .text,
      'Deniz Yılmaz',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    appearance.dispose();
    library.dispose();
    await tester.runAsync(() => dir.delete(recursive: true));
  });
  testWidgets('what LifeOS asked at install fills the profile step, to be '
      'checked and kept; a kept profile is not touched', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('folio-onboard-lifeos-'),
    ))!;
    final appearance = ThemeController(settingsPath: '${dir.path}/theme.json');
    final library = _Library();
    final saved = <LawyerProfile>[];
    var kept = const LawyerProfile();
    var asked = 0;
    var taken = 0;
    Widget screen() => MaterialApp(
      home: OnboardingScreen(
        library: library,
        appearance: appearance,
        store: _Store(),
        status: const OnboardingStatus(licenseAccepted: true),
        onDone: () {},
        loadProfile: () async => kept,
        saveProfile: (p) async => saved.add(p),
        lifeosTaken: () async => taken++,
        lifeosProfile: () async {
          asked++;
          return const LawyerProfile(
            lawyers: [
              Lawyer(
                name: 'Deniz Yılmaz',
                bar: 'Antalya',
                barNumber: '1234',
                tbbNumber: '56789',
              ),
            ],
            phone: '0242 000 00 00',
            email: 'deniz@example.com',
            kep: 'deniz@hs01.kep.tr',
            address: 'Muratpaşa/Antalya',
            officeName: 'Yılmaz Hukuk Bürosu',
          );
        },
      ),
    );
    String typed(String label) => tester
        .widget<TextField>(find.widgetWithText(TextField, label))
        .controller!
        .text;
    await tester.pumpWidget(screen());
    await _io(tester);
    expect(asked, 1);
    expect(
      find.byKey(const ValueKey('onboarding-lifeos-note')),
      findsOneWidget,
    );
    expect(typed('Ad soyad'), 'Deniz Yılmaz');
    expect(typed('Baro'), 'Antalya Barosu');
    expect(typed('Baro sicil no'), '1234');
    expect(typed('TBB sicil no'), '56789');
    expect(typed('TC kimlik no'), '');
    expect(typed('Telefon'), '0242 000 00 00');
    expect(typed('E-posta'), 'deniz@example.com');
    // Still the lawyer's to change before it is kept.
    await tester.enterText(find.widgetWithText(TextField, 'Telefon'), '0532');
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('onboarding-profile-next'))),
    );
    await _io(tester);
    final one = saved.single;
    // Shown and passed: not offered again at a later start.
    expect(taken, 1);
    expect(one.lawyer!.titled, 'Av. Deniz Yılmaz');
    expect(one.phone, '0532');
    expect(one.kep, 'deniz@hs01.kep.tr');
    expect(one.address, 'Muratpaşa/Antalya');
    expect(one.officeName, 'Yılmaz Hukuk Bürosu');

    // Once Folio has its lawyer, the LifeOS file is not asked again.
    kept = const LawyerProfile(lawyers: [Lawyer(name: 'Ece Kaya')]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen());
    await _io(tester);
    expect(asked, 1);
    expect(find.byKey(const ValueKey('onboarding-lifeos-note')), findsNothing);
    expect(typed('Ad soyad'), 'Ece Kaya');

    // No file, or a broken one: the step as it always was.
    kept = const LawyerProfile();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          library: library,
          appearance: appearance,
          store: _Store(),
          status: const OnboardingStatus(licenseAccepted: true),
          onDone: () {},
          loadProfile: () async => kept,
          saveProfile: (_) async {},
          lifeosProfile: () async => null,
        ),
      ),
    );
    await _io(tester);
    expect(find.byKey(const ValueKey('onboarding-lifeos-note')), findsNothing);
    expect(typed('Ad soyad'), '');
    await tester.pumpWidget(const SizedBox.shrink());
    appearance.dispose();
    library.dispose();
    await tester.runAsync(() => dir.delete(recursive: true));
  });
  testWidgets(
    'external preview can defer folders after accepting the license',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('folio-onboard-external-'),
      ))!;
      final store = _Store();
      final library = _Library();
      final appearance = ThemeController(
        settingsPath: '${dir.path}/theme.json',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingGate(
            library: library,
            appearance: appearance,
            store: store,
            externalDocument: true,
            child: const Text('Belge önizlemesi'),
          ),
        ),
      );
      await _io(tester);
      await tester.runAsync(() => tester.tap(find.text('Başlayalım')));
      await _io(tester);
      await tester.runAsync(() => tester.tap(find.byType(CheckboxListTile)));
      await tester.pump();
      await tester.runAsync(() => tester.tap(find.text('Onayla, belgeye geç')));
      await _io(tester);
      expect(find.text('Belge önizlemesi'), findsOneWidget);
      expect((await tester.runAsync(store.load))!.completed, isFalse);
      expect(library.added, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      library.dispose();
      appearance.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    },
  );

  // A phone or a Fold's cover turned on its side, or large type: the licence,
  // its checkbox and the buttons crowded each other out, and the buttons slid
  // over the text. The page now scrolls there, and each part stays usable.
  for (final (size, type) in const [
    (Size(844, 390), 1.0),
    (Size(844, 390), 2.0),
    (Size(568, 320), 1.0),
    (Size(568, 320), 1.6),
    (Size(320, 568), 2.0),
    (Size(390, 844), 1.0),
    (Size(1000, 900), 1.0),
  ]) {
    testWidgets('the licence fits and is accepted at '
        '${size.width.toInt()}x${size.height.toInt()}, type x$type', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = type;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('folio-onboard-short-'),
      ))!;
      final appearance = ThemeController(
        settingsPath: '${dir.path}/theme.json',
      );
      final library = _Library();
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            library: library,
            appearance: appearance,
            store: _Store(),
            status: const OnboardingStatus(),
            onDone: () {},
            pickFolder: () async => null,
            loadProfile: () async => const LawyerProfile(),
            saveProfile: (_) async {},
          ),
        ),
      );
      await tester.ensureVisible(find.text('Başlayalım'));
      await tester.runAsync(() => tester.tap(find.text('Başlayalım')));
      await _io(tester);
      expect(find.text('02 / KULLANIM LİSANSI'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The licence keeps room to be read.
      final licence = find.byType(Scrollbar).first;
      expect(tester.getSize(licence).height, greaterThanOrEqualTo(100));
      // Nothing is drawn over anything else: the checkbox, the privacy
      // notice and the button each come below the one before.
      final checkbox = find.byType(CheckboxListTile);
      final privacy = find.byKey(const ValueKey('onboarding-privacy'));
      final accept = find.widgetWithText(FilledButton, 'Onayla ve devam et');
      expect(
        tester.getTopLeft(checkbox).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(licence).dy),
      );
      expect(
        tester.getTopLeft(privacy).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(checkbox).dy),
      );
      expect(
        tester.getTopLeft(accept).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(privacy).dy),
      );
      await tester.ensureVisible(checkbox);
      await tester.pump();
      await tester.runAsync(() => tester.tap(checkbox));
      await tester.pump();
      await tester.ensureVisible(accept);
      await tester.pump();
      await tester.runAsync(() => tester.tap(accept));
      await _io(tester);
      expect(find.text('03 / AVUKAT PROFİLİ'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      library.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    });
  }

  for (final phone in [true, false]) {
    testWidgets('the editing tip speaks of '
        '${phone ? 'touch on a phone' : 'keys on a computer'}', (tester) async {
      phoneOverride = phone;
      addTearDown(() => phoneOverride = null);
      tester.view.physicalSize = phone
          ? const Size(400, 900)
          : const Size(1000, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('folio-onboard-tip-'),
      ))!;
      final appearance = ThemeController(
        settingsPath: '${dir.path}/theme.json',
      );
      final library = _Library();
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            library: library,
            appearance: appearance,
            store: _Store(),
            status: const OnboardingStatus(),
            onDone: () {},
            loadProfile: () async => const LawyerProfile(),
            saveProfile: (_) async {},
          ),
        ),
      );
      await tester.pump();
      expect(
        find.textContaining('Ctrl+S'),
        phone ? findsNothing : findsOneWidget,
      );
      expect(
        find.textContaining('dokunup Kaydet'),
        phone ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      library.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    });
  }
}
