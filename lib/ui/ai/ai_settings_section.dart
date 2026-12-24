import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/ai/ai_assistant.dart';
import '../../services/ai/ai_atolye.dart';
import '../../services/ai/ai_context.dart';
import '../../services/ai/ai_external.dart';
import '../../services/ai/ai_install.dart';
import '../../services/ai/ai_usage.dart';
import '../../services/ai/ai_groq.dart';
import '../../services/voice/ajan_bridge.dart';
import '../../services/voice/folio_ajan.dart';
import '../../services/voice/lifeos_tools.dart';
import '../desktop/quick_search_settings.dart';
import '../mobile/settings_parts.dart';
import 'ai_dialogs.dart';

/// Ayarlar › Yapay zekâ: the consent given once and its record, the AI
/// programs found on this computer with a way to sign in or install each,
/// the one used, and whether identity numbers are hidden.
class AiSettingsSection extends StatefulWidget {
  const AiSettingsSection({super.key});
  @override
  State<AiSettingsSection> createState() => _AiSettingsSectionState();
}

class _AiSettingsSectionState extends State<AiSettingsSection> {
  AiSettings _settings = const AiSettings();
  List<AiStatus>? _found;
  bool _store = false;

  /// Whether Folio is on Antigravity's own list of tools.
  bool _agyTools = false;

  /// The AI programs on this computer may use Folio ([FolioExternal]).
  bool _external = false;

  /// The models each installed program offers.
  final _offered = <AiProvider, List<String>>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _resumed = AppLifecycleListener(onResume: () => unawaited(_lookAgain()));
  }

  late final AppLifecycleListener _resumed;

  /// Atölye as it was when the list was made: installed, linked.
  (bool, bool)? _atolye;

  /// Back in sight: Atölye may have been installed or removed meanwhile.
  Future<void> _lookAgain() async {
    if (!AiAssistant.phone) return;
    await AiAtolye.look();
    final now = (AiAtolye.installed.value, AiAtolye.linked.value);
    if (mounted && _found != null && now != _atolye) await _load();
  }

  @override
  void dispose() {
    _resumed.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Atölye installed and linked, before the programs are listed.
    await AiAtolye.look();
    final atolye = (AiAtolye.installed.value, AiAtolye.linked.value);
    final settings = await AiSettings.load();
    final found = await AiAssistant.statuses();
    final store = AiAssistant.hasStore;
    final agyTools = await AiAssistant.antigravityFolio() != null;
    final offered = {
      for (final s in found)
        if (s.installed) s.provider: await AiAssistant.models(s.provider),
    };
    final used = await AiUsage.of();
    final external = Platform.isLinux && await FolioExternal.enabled();
    if (!mounted) return;
    setState(() {
      _external = external;
      _used = used.total;
      _settings = settings;
      _atolye = atolye;
      _found = found;
      _store = store;
      _agyTools = agyTools;
      _offered
        ..clear()
        ..addAll(offered);
    });
  }

  Future<void> _save(AiSettings settings) async {
    setState(() => _settings = settings);
    await settings.save();
  }

  static String _when(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  }

  Widget _program(AiStatus s) {
    final chosen = (_settings.provider ?? _firstUsable) == s.provider;
    final String subtitle;
    final Widget trailing;
    if (s.provider.viaApi) {
      return _api(s, chosen);
    }
    if (s.provider.viaAtolye && !s.installed) {
      subtitle = 'Termux’ta kurulu değil ya da köprüye ulaşılamadı';
      trailing = const SizedBox.shrink();
    } else if (s.provider.viaAtolye && s.signedIn == false) {
      subtitle = 'Termux’ta kurulu · oturumu Atölye’den açın';
      trailing = const SizedBox.shrink();
    } else if (!s.installed &&
        !_store &&
        AiInstall.offers(s.provider.command)) {
      subtitle = 'Kurulu değil · Folio kurabilir';
      trailing = FilledButton.tonal(
        key: ValueKey('ai-install-${s.provider.name}'),
        onPressed: () async {
          await showAiInstall(context, s.provider);
          await _load();
        },
        child: const Text('Kur'),
      );
    } else if (!s.installed) {
      subtitle = 'Kurulu değil';
      trailing = OutlinedButton(
        onPressed: () => _store
            ? unawaited(AiAssistant.openStore(s.provider))
            : unawaited(
                launchUrl(
                  Uri.parse(s.provider.installPage),
                  mode: LaunchMode.externalApplication,
                ),
              ),
        child: Text(_store ? 'Mağaza’da kur' : 'Nasıl kurulur?'),
      );
    } else if (s.signedIn == false) {
      subtitle = 'Kurulu · oturum açılmamış';
      trailing = s.provider.signsInFromFolio
          ? OutlinedButton(
              key: ValueKey('ai-login-${s.provider.name}'),
              onPressed: () async {
                await showAiLogin(context, s.provider);
                await _load();
              },
              child: const Text('Oturum aç'),
            )
          : const SizedBox.shrink();
    } else if (s.outdated && AiInstall.offers(s.provider.command)) {
      subtitle =
          'Sürüm ${s.version} eski: Opus 5.6 ve Sonnet 5.6 yerine 5.5 '
          'modelleri çalışıyor. Folio güncelleyebilir.';
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!chosen)
            TextButton(
              onPressed: () => _save(_settings.copyWith(provider: s.provider)),
              child: const Text('Bunu kullan'),
            ),
          FilledButton.tonal(
            key: ValueKey('ai-update-${s.provider.name}'),
            onPressed: () async {
              await showAiUpdate(context, s.provider);
              await _load();
            },
            child: const Text('Güncelle'),
          ),
        ],
      );
    } else {
      subtitle = switch (s) {
        AiStatus(account: final a?) => 'Oturum açık · $a',
        AiStatus(signedIn: true) => 'Oturum açık',
        _ =>
          'Kurulu · oturumu ilk soruda denetlenir; açık değilse '
              'Antigravity’yi bir kez kendi penceresinde açıp girin',
      };
      trailing = chosen
          ? const Chip(label: Text('Kullanılıyor'))
          : TextButton(
              onPressed: () => _save(_settings.copyWith(provider: s.provider)),
              child: const Text('Bunu kullan'),
            );
    }
    return SettingsRow(
      key: ValueKey('ai-provider-${s.provider.name}'),
      icon: Icons.smart_toy_outlined,
      title: s.provider.label,
      subtitle: subtitle,
      stackOnNarrow: s.outdated,
      status: s.usable ? const Color(0xFF157A52) : Colors.grey,
      trailing: trailing,
    );
  }

  /// What the lawyer reads before giving a service's key: where to get
  /// one, and what the service does with what is sent.
  static String _note(ApiService a) => switch (a) {
    ApiService.groq =>
      'Anahtarı Groq hesabınızın API Keys sayfasından alın. Ücretsiz '
          'katmanın dakikalık sınırı tek bir hukuk sorusuna yetmez; ücretli '
          'katman gerekir.',
    ApiService.gemini =>
      'Anahtarı Google AI Studio’dan alın (Get API key). Varsayılan model '
          'Gemini 3.8 Flash; Normal düzeyde orta, Güçlü düzeyde yüksek '
          'düşünmeyle çalışır. Faturalandırması açık (ücretli) bir hesapta '
          'Google, gönderdiğiniz metni ve cevapları ürünlerini ya da '
          'modellerini geliştirmek için kullanmaz; yalnız kötüye kullanımı '
          'denetlemek için kısa süre kayıt tutar. Ücretsiz katmanda ise '
          'veriler model geliştirmede kullanılabilir ve insanlar tarafından '
          'okunabilir: müvekkil evrakı için ücretli katmanı kullanın.',
    ApiService.openai =>
      'Anahtarı OpenAI hesabınızın API keys sayfasından alın. API ile '
          'gönderilen veriler, siz izin vermedikçe OpenAI’ın modellerini '
          'eğitmek için kullanılmaz.',
    ApiService.anthropic =>
      'Anahtarı Claude Console’dan (API Keys) alın. Güçlü düzeyde Claude '
          'Opus 5.6, Normal’de Sonnet 5.6, Hafif’te Haiku 5.5 çalışır. API '
          'ile gönderilen veriler, siz izin vermedikçe Anthropic’in '
          'modellerini eğitmek için kullanılmaz.',
  };

  /// A service's API: no program, the lawyer's own key, kept in the
  /// system's keyring.
  Widget _api(AiStatus s, bool chosen) => SettingsRow(
    key: ValueKey('ai-provider-${s.provider.name}'),
    stackOnNarrow: true,
    icon: Icons.key_outlined,
    title: s.provider.label,
    subtitle: s.installed
        ? 'Anahtar girildi · Folio ${ApiService.of(s.provider)!.label}’a '
              'kendisi sorar, araçları ve denetimiyle'
        : '${s.provider.company} hesabınızdan aldığınız API anahtarıyla. '
              'Program kurmak gerekmez.',
    status: s.usable ? const Color(0xFF157A52) : Colors.grey,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s.installed && chosen)
          const Chip(label: Text('Kullanılıyor'))
        else if (s.installed)
          TextButton(
            onPressed: () => _save(_settings.copyWith(provider: s.provider)),
            child: const Text('Bunu kullan'),
          ),
        TextButton(
          key: ValueKey('ai-${s.provider.name}-key'),
          onPressed: () async {
            final api = ApiService.of(s.provider)!;
            if (s.installed) {
              await GroqChat.removeKey(api);
            } else if (!await _askKey(api)) {
              return;
            }
            await _load();
          },
          child: Text(s.installed ? 'Anahtarı kaldır' : 'Anahtar gir'),
        ),
      ],
    ),
  );

  /// The key asked of the lawyer, checked with the service, then kept.
  Future<bool> _askKey(ApiService api) async {
    final field = TextEditingController();
    String? said;
    var checking = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text('${api.label} API anahtarı'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_note(api)} Folio anahtarı bu '
                  '${AiAssistant.phone ? 'cihazın' : 'bilgisayarın'} anahtar '
                  'deposunda saklar; sorular bu '
                  '${AiAssistant.phone ? 'cihazdan' : 'bilgisayardan'} doğrudan '
                  '${api.label}’a gider.',
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => unawaited(
                    launchUrl(
                      Uri.parse(api.keysPage),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Anahtar sayfasını aç'),
                ),
                TextField(
                  key: ValueKey('ai-${api.name}-key-field'),
                  controller: field,
                  obscureText: true,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'API anahtarı',
                    hintText: switch (api) {
                      ApiService.groq => 'gsk_…',
                      ApiService.gemini => 'AIza…',
                      ApiService.openai => 'sk-…',
                      ApiService.anthropic => 'sk-ant-…',
                    },
                    errorText: said,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: checking
                  ? null
                  : () async {
                      final key = field.text.trim();
                      if (key.isEmpty) return;
                      setDialog(() {
                        checking = true;
                        said = null;
                      });
                      var wrong = await GroqChat.checkKey(key, api);
                      if (wrong == null && !await GroqChat.saveKey(key, api)) {
                        wrong =
                            'Bu bilgisayarda anahtar deposu yok; anahtar '
                            'güvenle saklanamadı.';
                      }
                      if (!context.mounted) return;
                      if (wrong == null) {
                        Navigator.pop(context, true);
                        return;
                      }
                      setDialog(() {
                        checking = false;
                        said = wrong;
                      });
                    },
              child: Text(checking ? 'Denetleniyor…' : 'Kaydet'),
            ),
          ],
        ),
      ),
    );
    field.dispose();
    return saved == true;
  }

  /// Folio's tools on Antigravity's own list, put there or taken off at the
  /// lawyer's word.
  Widget _antigravityTools() => SettingsRow(
    key: const ValueKey('ai-agy-tools-row'),
    icon: Icons.menu_book_outlined,
    title: 'Antigravity’de Folio’nun araçları',
    subtitle: _agyTools
        ? 'Eklendi. Antigravity kanun maddesini ve kararı Folio’dan okur.'
        : 'Eklenmedi. Antigravity kanun maddesini ve kararı Folio’dan '
              'okuyamaz.',
    status: _agyTools ? const Color(0xFF157A52) : Colors.grey,
    trailing: TextButton(
      key: const ValueKey('ai-agy-tools-toggle'),
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        try {
          if (_agyTools) {
            await AiAssistant.removeFromAntigravity();
          } else {
            if (!await askAntigravityTools(context)) return;
            await AiAssistant.addToAntigravity();
          }
        } on AiFailure catch (e) {
          messenger.showSnackBar(SnackBar(content: Text(e.message)));
        }
        await _load();
      },
      child: Text(_agyTools ? 'Kaldır' : 'Ekle'),
    ),
  );

  /// The switch for every AI feature. Turned off, nothing of them is shown
  /// and Folio comes off Antigravity's list of tools.
  Widget _main() => SettingsRow(
    key: const ValueKey('ai-enabled'),
    icon: Icons.auto_awesome_outlined,
    title: 'Yapay zekâ özelliklerini kullan',
    subtitle: _settings.enabled
        ? AiAssistant.phone
              ? 'Açık. Yapay zekâ sayfası ve dosyaların Yapay zekâ sekmesi '
                    'görünür.'
              : 'Açık. Belge önizlemesinde yapay zekâ düğmesi görünür.'
        : 'Kapalı. Folio’da yapay zekâyla ilgili hiçbir düğme ya da '
              'pencere görünmez.',
    trailing: settingsSwitch(_settings.enabled, (v) async {
      await _save(_settings.copyWith(enabled: v));
      if (!v && _agyTools) {
        try {
          await AiAssistant.removeFromAntigravity();
        } catch (_) {}
        await _load();
      }
    }),
  );

  /// The model [provider] runs for [tier], to choose from what it offers.
  Widget _model(AiProvider provider, AiTier tier) {
    final current = _settings.modelFor(provider, tier);
    final choices = {current, ...?_offered[provider]}.toList();
    return SettingsRow(
      key: ValueKey('ai-model-${provider.name}-${tier.name}'),
      icon: switch (tier) {
        AiTier.strong => Icons.workspace_premium_outlined,
        AiTier.deep => Icons.psychology_outlined,
        AiTier.normal => Icons.bolt_outlined,
        AiTier.light => Icons.speed_outlined,
      },
      title: '${provider.label} · ${tier.label}',
      subtitle: tier.detail,
      trailing: DropdownButton<String>(
        value: current,
        isDense: true,
        underline: const SizedBox.shrink(),
        items: [
          for (final m in choices) DropdownMenuItem(value: m, child: Text(m)),
        ],
        onChanged: (m) {
          if (m == null) return;
          final models = Map<String, String>.of(_settings.models);
          final key = '${provider.name}.${tier.name}';
          if (m == provider.defaultModel(tier)) {
            models.remove(key);
          } else {
            models[key] = m;
          }
          unawaited(_save(_settings.copyWith(models: models)));
        },
      ),
    );
  }

  AiProvider? get _firstUsable {
    for (final s in _found ?? const <AiStatus>[]) {
      if (s.usable) return s.provider;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_main(), if (_settings.enabled) ..._features(found)],
    );
  }

  /// This month's tokens on every own device, and the month's limit.
  int _used = 0;

  static const _limits = [1000000, 5000000, 20000000, 100000000];

  Widget _usage() => SettingsRow(
    key: const ValueKey('ai-usage'),
    icon: Icons.data_usage_rounded,
    title: 'Bu ayki kullanım: ${AiUsage.shown(_used)} token',
    subtitle: _settings.monthlyTokens == null
        ? 'API anahtarlarınızla bütün cihazlarınızda. Sınır yok.'
        : 'API anahtarlarınızla bütün cihazlarınızda. Sınıra ulaşınca bu ay '
              'soru gönderilmez.',
    stackOnNarrow: true,
    trailing: DropdownButton<int>(
      key: const ValueKey('ai-usage-limit'),
      value: _settings.monthlyTokens ?? 0,
      underline: const SizedBox.shrink(),
      items: [
        const DropdownMenuItem(value: 0, child: Text('Sınır yok')),
        for (final l in {..._limits, ?_settings.monthlyTokens})
          if (l > 0)
            DropdownMenuItem(value: l, child: Text('Ayda ${AiUsage.shown(l)}')),
      ],
      onChanged: (v) => unawaited(
        _save(
          v == null || v == 0
              ? _settings.copyWith(noLimit: true)
              : _settings.copyWith(monthlyTokens: v),
        ),
      ),
    ),
  );

  /// How long a Claude Code conversation grows before its next question
  /// starts a new session from Folio's record of it (AiContext).
  Widget _ceiling() => SettingsRow(
    key: const ValueKey('ai-context-ceiling'),
    icon: Icons.compress_rounded,
    title: 'Uzun sohbeti yeniden başlat',
    subtitle: _settings.contextCeiling == 0
        ? 'Kapalı. Uzun sohbetin bütün geçmişi her soruda yeniden gönderilir; '
              'aboneliğinizin kotası daha çabuk dolar.'
        : 'Sohbet ${AiContext.shown(_settings.contextCeiling)} tokeni '
              'geçince bir sonraki soruda Claude yeni oturumla başlar. Önceki '
              'sorular ve cevaplar aynen, eklediğiniz belgeler ve okunan '
              'evrak, karar, kanun maddelerinin listesi yeniden verilir. '
              'Cevap yazılırken hiçbir şey kesilmez.',
    stackOnNarrow: true,
    trailing: DropdownButton<int>(
      key: const ValueKey('ai-context-ceiling-value'),
      value: _settings.contextCeiling,
      underline: const SizedBox.shrink(),
      items: [
        const DropdownMenuItem(value: 0, child: Text('Kapalı')),
        for (final c in AiContext.choices)
          DropdownMenuItem(
            value: c,
            child: Text('${AiContext.shown(c)} token'),
          ),
      ],
      onChanged: (v) => unawaited(
        _save(
          _settings.copyWith(contextCeiling: v ?? AiContext.defaultCeiling),
        ),
      ),
    ),
  );

  /// Atölye not yet linked: its own screen asks the lawyer once.
  Widget _atolyeConnect() => SettingsRow(
    key: const ValueKey('ai-atolye-connect'),
    icon: Icons.phone_android_outlined,
    title: 'Atölye',
    subtitle:
        'Folio’yu Atölye’ye bağlayın; Atölye bir kez izin ister ve Folio’ya '
        'yalnız kendi oturumlarını açabilen bir anahtar verir.',
    status: Colors.grey,
    trailing: FilledButton.tonal(
      onPressed: () async {
        final said = await AiAtolye.connect();
        if (!mounted) return;
        if (said != null) {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(said)));
        }
        await _load();
      },
      child: const Text('Bağla'),
    ),
  );

  /// Atölye linked: the link may be taken off here too.
  Widget _atolyeForget() => SettingsRow(
    key: const ValueKey('ai-atolye-forget'),
    icon: Icons.link_rounded,
    title: 'Atölye bağlantısı',
    subtitle:
        'Bağlı. Atölye › Ayarlar › Bağlı uygulamalar’dan da kaldırılabilir.',
    status: const Color(0xFF157A52),
    trailing: TextButton(
      onPressed: () async {
        // A chosen Atölye program is no longer usable: the first usable
        // one answers, as for any program signed out.
        await AiAtolye.forget();
        await _load();
      },
      child: const Text('Bağlantıyı kaldır'),
    ),
  );

  /// A provider's row, Antigravity's tools, and its models once usable.
  List<Widget> _provider(AiStatus s) => [
    _program(s),
    if (s.provider == AiProvider.antigravity && s.installed)
      _antigravityTools(),
    if (s.installed)
      // The deep tier runs the strong tier's model.
      for (final tier in AiTier.values)
        if (tier != AiTier.deep) _model(s.provider, tier),
  ];

  /// A part of the list's title, written in capitals (Dart's toUpperCase
  /// makes Turkish "i" an "I").
  Widget _heading(String title, String? note) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .8,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(
              note,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _features(List<AiStatus>? found) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Text(
        aiIntroText(),
        style: TextStyle(
          fontSize: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
    if (found == null)
      const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      )
    else ...[
      // The programs and the keys apart: one list of both was hard to read
      // (21 Kasım 2026). Each one's models under it.
      if (found.any((s) => s.provider.isProgram)) ...[
        _heading(
          'BİLGİSAYARDAKİ PROGRAMLAR',
          'Kendi aboneliğinizle; kurulu programın oturumu kullanılır.',
        ),
        for (final s in found)
          if (s.provider.isProgram) ..._provider(s),
        if (found.any((s) => s.provider == AiProvider.claude && s.installed))
          _ceiling(),
      ],
      // Only on a phone with Atölye: without it, nothing of it is shown.
      if (AiAssistant.phone && AiAtolye.installed.value) ...[
        _heading(
          'TELEFONDAKİ PROGRAMLAR (TERMUX · ATÖLYE)',
          'Claude Code ve Codex, Atölye’nin Termux’ta çalıştırdığı '
              'kendi aboneliğinizle. Belgenin metni mesajla gider; Folio’nun '
              'hukuk araçları bu programlara verilmez.',
        ),
        if (!AiAtolye.linked.value)
          _atolyeConnect()
        else ...[
          for (final s in found)
            if (s.provider.viaAtolye) ..._provider(s),
          _atolyeForget(),
        ],
      ],
      if (found.any((s) => s.provider.viaApi)) ...[
        _heading(
          'API ANAHTARLARI',
          'Sağlayıcıdan aldığınız anahtarla; kullandıkça ödenir.',
        ),
        for (final s in found)
          if (s.provider.viaApi) ..._provider(s),
        if (found.any((s) => s.provider.viaApi && s.installed)) _usage(),
      ],
    ],
    // Folio Ajan's voice: Linux's desktop and Windows have it.
    if (FolioAjan.instance.available) ...[
      _heading(
        'FOLIO AJAN · SESLİ KONUŞMA',
        'Sesli konuşma, “Ajan açıl” ve ses hizmeti seçimi.',
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: AjanVoiceSettings(),
      ),
    ],
    _heading('GİZLİLİK VE İZİNLER', null),
    SettingsRow(
      key: const ValueKey('ai-mask'),
      icon: Icons.shield_outlined,
      title: 'Göndermeden önce TC kimlik numaralarını gizle',
      subtitle: _settings.mask
          ? 'Belgedeki geçerli TC kimlik numaraları yıldızla gönderilir.'
          : 'Belge olduğu gibi gönderilir.',
      trailing: settingsSwitch(
        _settings.mask,
        (v) => _save(_settings.copyWith(mask: v)),
      ),
    ),
    if (Platform.isLinux)
      SettingsRow(
        key: const ValueKey('ai-external'),
        stackOnNarrow: true,
        icon: Icons.hub_outlined,
        title: 'Bu bilgisayardaki yapay zekâ programları',
        subtitle: _external
            ? 'Açık. Folio Ajan ya da MCP bağlanan başka bir program (Claude '
                  'Code, Codex…) Folio’da görebildiğiniz her şeyi okuyabilir; '
                  'yalnız ajandaya kayıt ve not ekleyebilir. Gizli notlar ve '
                  'yetkiniz olmayan para bilgisi verilmez. Bağlantı komutu: '
                  '${Platform.resolvedExecutable} --mcp --dis'
            : 'Kapalı. Açarsanız bu bilgisayardaki yapay zekâ programları '
                  'Folio’nun bütün verisini okuyabilir ve ajandaya kayıt, not '
                  'ekleyebilir. Yalnız bu bilgisayarda geçerlidir.',
        trailing: settingsSwitch(_external, (v) async {
          await FolioExternal.setEnabled(v);
          if (mounted) setState(() => _external = v);
        }),
      ),
    if (LifeosTools.installed)
      SettingsRow(
        key: const ValueKey('ai-lifeos-mcp'),
        stackOnNarrow: true,
        icon: Icons.computer_outlined,
        title: 'LifeOS MCP',
        subtitle: _settings.lifeosMcp
            ? 'Açık. Folio Ajan LifeOS’un bütün araçlarını kullanır: bu '
                  'bilgisayarın sorunları, e-imza, yazıcılar, servisler ve '
                  'kayıtlı SSH sunucularınız. Değişiklik yapan her işten '
                  'önce Folio Ajan ekranında onayınızı ister.'
            : 'Kapalı. Açarsanız Folio Ajan “e-imzam neden çalışmıyor”, '
                  '“sunucularım ayakta mı” gibi sorularda LifeOS’un '
                  'araçlarını kullanır. Değişiklik yapan her işten önce '
                  'onayınızı ister.',
        trailing: settingsSwitch(_settings.lifeosMcp, (v) async {
          await _save(_settings.copyWith(lifeosMcp: v));
          // Folio Ajan, its own program, reads it again.
          await AjanBridge.toAjan(const [AjanBridge.settings]);
        }),
      ),
    SettingsRow(
      key: const ValueKey('ai-consent-row'),
      stackOnNarrow: true,
      icon: Icons.verified_user_outlined,
      title: _settings.consented
          ? 'Kullanım onayı verildi'
          : 'Kullanım onayı verilmedi',
      subtitle: _settings.consented
          ? [
              if (_settings.consentAt case final at?) _when(at),
              ?_settings.consentBy,
              'onay metni sürüm ${_settings.consentVersion}',
            ].join(' · ')
          : 'İlk belgeyi gönderirken bir kez sorulur.',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => showAiConsentText(context),
            child: const Text('Metni göster'),
          ),
          if (_settings.consented)
            TextButton(
              key: const ValueKey('ai-consent-revoke'),
              onPressed: () => _save(_settings.copyWith(revoke: true)),
              child: const Text('Onayı geri al'),
            ),
        ],
      ),
    ),
  ];
}

/// What the AI settings say first: the programs where they run (Linux),
/// the services' APIs everywhere.
String aiIntroText({bool programs = false}) => AiAssistant.phone
    ? [
        'Kendi API anahtarınızla Gemini, ChatGPT ya da Claude’la bu '
            'telefondan doğrudan soru sorarsınız.',
        'Yapay zekâ sayfasından ve dosyaların Yapay zekâ sekmesinden '
            'kullanılır. İstekler telefondan doğrudan sağlayıcıya gider; '
            'Folio araya sunucu koymaz.',
        'Anahtar girmezseniz sorularınızı bilgisayarınızdaki Folio, '
            'açıldığında cevaplar.',
      ].join(' ')
    : [
        if (programs || Platform.isLinux || Platform.isWindows)
          'Bilgisayarınızda kurulu Claude, Codex ya da Antigravity ile kendi '
              'aboneliğinizle, ya da kendi API anahtarınızla Gemini, ChatGPT, '
              'Claude ya da Groq’la soru sorarsınız.'
        else
          'Kendi API anahtarınızla Gemini, ChatGPT, Claude ya da Groq’la soru '
              'sorarsınız; program kurmanız gerekmez.',
        'Kenar çubuğundaki Yapay zekâ sayfasından, belge önizlemesinden, '
            'dosyaların Yapay zekâ sekmesinden ve UETS tebligatlarından süre ile '
            'yapılacak iş çıkarırken kullanılır. İstekler bu bilgisayardan '
            'doğrudan sağlayıcıya gider; Folio araya sunucu koymaz.',
        if (programs || Platform.isLinux || Platform.isWindows)
          'Telefonunuzdan sorduğunuz soruları da bu bilgisayar cevaplar.',
      ].join(' ');
