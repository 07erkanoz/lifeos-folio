import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/ai/ai_assistant.dart';
import '../../services/ai/ai_install.dart';
import '../../services/ai/ai_login.dart';
import '../../services/editor/lawyer_profile.dart';

/// The consent asked once, before the first document is sent to an AI
/// program, and kept ([AiSettings]); never asked again unless its text
/// changes. True when given.
Future<bool> askAiConsent(BuildContext context) async {
  final settings = await AiSettings.load();
  if (settings.consented) return true;
  if (!context.mounted) return false;
  final given = await showDialog<bool>(
    context: context,
    builder: (_) => const _ConsentDialog(),
  );
  if (given != true) return false;
  String? who;
  try {
    who = (await LawyerProfile.load()).lawyer?.titled;
  } catch (_) {}
  await (await AiSettings.load())
      .copyWith(
        consentVersion: AiSettings.currentConsent,
        consentAt: DateTime.now(),
        consentBy: who,
      )
      .save();
  return true;
}

/// The consent's text, to read again from the settings.
Future<void> showAiConsentText(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _ConsentDialog(readOnly: true),
);

class _ConsentDialog extends StatefulWidget {
  const _ConsentDialog({this.readOnly = false});
  final bool readOnly;
  @override
  State<_ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends State<_ConsentDialog> {
  bool _read = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const ValueKey('ai-consent'),
      // A short window still shows the buttons.
      scrollable: true,
      title: const Text('Yapay zekâ kullanım onayı'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final point in aiConsentPoints)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: Icon(Icons.circle, size: 6, color: scheme.outline),
                    ),
                    Expanded(
                      child: Text(
                        point,
                        style: const TextStyle(fontSize: 13.5, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
            if (!widget.readOnly) ...[
              const SizedBox(height: 6),
              CheckboxListTile(
                key: const ValueKey('ai-consent-read'),
                value: _read,
                onChanged: (v) => setState(() => _read = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Okudum; yukarıdakileri ve Kullanım Koşulları’nın 5. '
                  'maddesini (Yapay zekâ özellikleri) kabul ediyorum.',
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: widget.readOnly
          ? [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Kapat'),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Vazgeç'),
              ),
              FilledButton(
                key: const ValueKey('ai-consent-accept'),
                onPressed: _read ? () => Navigator.pop(context, true) : null,
                child: const Text('Kabul ediyorum'),
              ),
            ],
    );
  }
}

/// [provider]'s sign-in, run in Folio's window: the browser is opened at
/// the program's page, a code shown when it gives one. True when the
/// lawyer is signed in.
Future<bool> showAiLogin(BuildContext context, AiProvider provider) async {
  final login = AiLogin(provider);
  unawaited(login.start(openSignInPage));
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _LoginDialog(login: login),
  );
  login.dispose();
  return ok == true;
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.login});
  final AiLogin login;
  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  @override
  void initState() {
    super.initState();
    widget.login.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    if (widget.login.done == true) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.login.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final login = widget.login;
    final scheme = Theme.of(context).colorScheme;
    final failed = login.done == false;
    return AlertDialog(
      key: const ValueKey('ai-login'),
      title: Text('${login.provider.label}’da oturum açın'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (failed)
              Text(
                login.error ?? 'Oturum açılamadı.',
                style: TextStyle(color: scheme.error),
              )
            else if (login.address == null)
              const Row(
                children: [
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 12),
                  Text('Giriş sayfası hazırlanıyor…'),
                ],
              )
            else ...[
              Text(
                login.code == null
                    ? 'Tarayıcınızda açılan sayfada '
                          '${login.provider.company} hesabınızla girin ve '
                          'izin verin.'
                    : 'Tarayıcınızda açılan sayfada '
                          '${login.provider.company} hesabınızla girin ve bu '
                          'kodu yazın:',
                style: const TextStyle(height: 1.45),
              ),
              if (login.code case final code?) ...[
                const SizedBox(height: 12),
                Center(
                  child: SelectableText(
                    code,
                    key: const ValueKey('ai-login-code'),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 24,
                      letterSpacing: 3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // The address itself: when no browser opened, it is copied
              // or typed from here.
              SelectableText(
                login.address!,
                key: const ValueKey('ai-login-address'),
                style: TextStyle(fontSize: 11.5, color: scheme.primary),
                maxLines: 2,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Onayınız bekleniyor…',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (login.address != null && !failed)
          TextButton(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: login.address!)));
              unawaited(openSignInPage(Uri.parse(login.address!)));
            },
            child: const Text('Sayfayı yeniden aç'),
          ),
        TextButton(
          onPressed: () {
            login.cancel();
            Navigator.pop(context, false);
          },
          child: Text(failed ? 'Kapat' : 'Vazgeç'),
        ),
      ],
    );
  }
}

/// [provider]'s program installed by Folio with its maker's own script,
/// its folder put on the PATH, and the sign-in opened in the browser
/// right after (Claude, Codex). True when it is installed.
Future<bool> showAiInstall(BuildContext context, AiProvider provider) async {
  final installed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _InstallDialog(provider: provider),
  );
  if (installed != true) return false;
  // Antigravity asks for its sign-in in its own window, the first time it
  // is run; that opens the browser.
  if (provider == AiProvider.antigravity) {
    if (AiAssistant.find(provider.command) case final path?) {
      await AiInstall.openInTerminal(path);
    }
    return true;
  }
  if (provider.signsInFromFolio && context.mounted) {
    final status = await AiAssistant.status(provider);
    if (status.signedIn != true && context.mounted) {
      await showAiLogin(context, provider);
    }
  }
  return true;
}

/// [provider]'s program brought to its newest version with its maker's
/// own script, in the person's own folder, without an administrator; the
/// session it has stays. True when it is new enough.
Future<bool> showAiUpdate(BuildContext context, AiProvider provider) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InstallDialog(provider: provider, update: true),
    ) ==
    true;

/// Offered once while Folio is open, before a question goes to a program
/// too old for the model asked for. The question goes on either way: an
/// old one answers with the models before.
Future<void> offerAiUpdate(
  BuildContext context,
  AiProvider provider,
  String model,
) async {
  if (_updateOffered ||
      !const {'opus', 'sonnet'}.contains(model) ||
      !AiInstall.offers(provider.command) ||
      !await AiAssistant.outdated(provider) ||
      !context.mounted) {
    return;
  }
  _updateOffered = true;
  final agreed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('ai-update-offer'),
      title: Text('${provider.label} güncellensin mi?'),
      content: const SizedBox(
        width: 440,
        child: Text(
          'Bu bilgisayardaki Claude Code eski olduğu için sorularınızı '
          'Opus 5.5 ve Sonnet 5.5 yanıtlıyor. Güncellenince Opus 5.6 ve '
          'Sonnet 5.6 kullanılır. Yönetici izni gerekmez, oturumunuz açık '
          'kalır.',
          style: TextStyle(height: 1.45),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('ai-update-later'),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Şimdi değil'),
        ),
        FilledButton(
          key: const ValueKey('ai-update-accept'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Güncelle'),
        ),
      ],
    ),
  );
  if (agreed == true && context.mounted) await showAiUpdate(context, provider);
}

bool _updateOffered = false;

/// The offer made again, in a test.
@visibleForTesting
void resetAiUpdateOffer() => _updateOffered = false;

class _InstallDialog extends StatefulWidget {
  const _InstallDialog({required this.provider, this.update = false});
  final AiProvider provider;

  /// A newer version of an installed program, not its first.
  final bool update;
  @override
  State<_InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends State<_InstallDialog> {
  final _lines = <String>[];
  final _stop = Completer<void>();

  /// Null while it runs.
  bool? _done;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    final command = widget.provider.command;
    var ok = false;
    try {
      ok = await AiInstall.run(
        command,
        said: (line) {
          if (!mounted) return;
          setState(() {
            _lines.add(line);
            if (_lines.length > 200) _lines.removeAt(0);
          });
        },
        stop: _stop,
      );
    } catch (e) {
      _problem = Platform.isWindows
          ? 'PowerShell başlatılamadı.'
          : 'Kurulum başlatılamadı: bash ve curl gerekiyor.';
    }
    final path = AiAssistant.find(command);
    // An update leaves the PATH as the person has it: Folio takes the
    // newest copy itself.
    if (path != null && !widget.update) {
      await AiInstall.onPath(AiInstall.folderOf(path));
    }
    final old = widget.update && await AiAssistant.outdated(widget.provider);
    if (!mounted) return;
    setState(() {
      _done = ok && path != null && !old;
      if (_done != true) {
        _problem ??= ok && old
            ? 'Kurulum programı bitti ama ${widget.provider.label} hâlâ eski '
                  'sürümde. Biraz sonra yeniden deneyin.'
            : ok
            ? 'Kurulum bitti ama ${widget.provider.label} bulunamadı.'
            : '${widget.update ? 'Güncelleme' : 'Kurulum'} tamamlanamadı. '
                  'İnternet bağlantınızı denetleyip yeniden deneyin.';
      }
    });
    if (_done == true) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted) Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = widget.provider.label;
    return AlertDialog(
      key: const ValueKey('ai-install'),
      title: Text('$label ${widget.update ? 'güncelleniyor' : 'kuruluyor'}'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.provider.company}’ın kendi kurulum programı '
              'çalışıyor; yönetici izni gerekmez. ${switch (widget) {
                _InstallDialog(update: true) => 'Oturumunuz açık kalır.',
                _InstallDialog(provider: AiProvider.antigravity) => 'Bittiğinde kendi penceresinde açılır; Google hesabınızla girin.',
                _ => 'Bittiğinde tarayıcınızda oturum açma sayfası açılır.',
              }}',
              style: const TextStyle(height: 1.45),
            ),
            const SizedBox(height: 12),
            if (_done == null)
              const LinearProgressIndicator()
            else if (_done == true)
              Text(
                '$label ${widget.update ? 'güncellendi' : 'kuruldu'}.',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF157A52),
                ),
              )
            else
              Text(_problem!, style: TextStyle(color: scheme.error)),
            if (_lines.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('ai-install-log'),
                height: 120,
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: SelectableText(
                    _lines.join('\n'),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (_done == null && !_stop.isCompleted) _stop.complete();
            Navigator.pop(context, false);
          },
          child: Text(_done == null ? 'Vazgeç' : 'Kapat'),
        ),
      ],
    );
  }
}

/// Asks before Folio puts its tools on Antigravity's own list, which holds
/// for all of Antigravity's sessions and not only Folio's questions. True
/// when the lawyer agrees.
Future<bool> askAntigravityTools(BuildContext context) async {
  final given = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('ai-agy-tools'),
      scrollable: true,
      title: const Text('Folio’nun araçları Antigravity’ye eklensin mi?'),
      content: const SizedBox(
        width: 480,
        child: Text(
          'Antigravity araçlarını kendi ayar dosyasında tutar ve her soruda '
          'ayrıca araç almaz. Bu yüzden Folio, kanun maddesi ve karar okuma '
          'araçlarını Antigravity’nin ayarlarına ekler. Eklenmezse '
          'Antigravity madde ve karar metnini Folio’dan okuyamaz.\n\n'
          'Bu kayıt Antigravity’nin bütün oturumlarında görünür. Kanun ve '
          'karar araçları yalnız okur. Dosya ve evrak araçları yalnız '
          'Folio’dan sorduğunuz sorularda ve o soruya bağlı dosya için '
          'açılır.\n\n'
          'Kaydı istediğiniz zaman Ayarlar’dan kaldırabilirsiniz. Folio’da '
          'yapay zekâ özelliklerini kapattığınızda kayıt da kaldırılır.',
          style: TextStyle(fontSize: 13.5, height: 1.45),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          key: const ValueKey('ai-agy-tools-accept'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Ekle'),
        ),
      ],
    ),
  );
  return given == true;
}

/// A sign-in page in the lawyer's browser. On Linux the desktop's own
/// opener first: from Settings the sign-in pages of Codex and Claude did
/// not open (22 Kasım 2026); url_launcher if it is not there.
Future<void> openSignInPage(Uri address) async {
  if (Platform.isLinux) {
    for (final opener in ['xdg-open', 'kde-open', 'gio']) {
      try {
        final args = opener == 'gio' ? ['open', '$address'] : ['$address'];
        await Process.start(opener, args, mode: ProcessStartMode.detached);
        return;
      } catch (_) {
        // Not on this desktop: the next.
      }
    }
  }
  await launchUrl(address, mode: LaunchMode.externalApplication);
}
