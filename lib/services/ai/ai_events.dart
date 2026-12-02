import 'dart:convert';

/// What the lawyer's AI program does on its way to the answer, as Folio
/// shows it while it works: a tool of Folio's it calls ([AiStep]), what it
/// thinks or remarks on the way ([AiThought]), and the answer as it writes
/// it ([AiWriting]).
sealed class AiEvent {
  const AiEvent();
}

class AiStep extends AiEvent {
  const AiStep(this.id, this.tool, {this.args = const {}, this.done = false});
  final String id, tool;
  final Map<String, Object?> args;
  final bool done;

  /// The step as the lawyer reads it: "Kanun maddesi okunuyor · TBK m.49",
  /// in the past once done.
  String get label {
    final (now, past) = _labels[tool] ?? ('$tool çalışıyor', '$tool çalıştı');
    final what = switch (tool) {
      'mevzuat_madde' => '${args['kanun'] ?? ''} m.${args['madde'] ?? ''}',
      'mevzuat_icindekiler' ||
      'mevzuat_ara' => '${args['kanun'] ?? args['ifade'] ?? ''}',
      'karar_ara' ||
      'mevzuat_belge_ara' ||
      'doktrin_ara' ||
      'kurul_karar_ara' => '${args['sorgu'] ?? ''}',
      'karar_getir' => '${args['kunye'] ?? ''}',
      'kunye_dogrula' => 'E.${args['esas'] ?? ''} K.${args['karar'] ?? ''}',
      'ceza_hesapla' => '${args['suc'] ?? ''}',
      'mevzuat_toplu' => [
        for (final m in args['maddeler'] as List? ?? const [])
          m is Map ? '${m['kanun'] ?? ''} m.${m['madde'] ?? ''}' : '$m',
      ].join(', '),
      'sure_hesapla' =>
        '${args['madde'] ?? ''} · ${args['miktar'] ?? ''} ${switch (args['birim']) {
          'gun' => 'gün',
          'is_gunu' => 'iş günü',
          'hafta' => 'hafta',
          'ay' => 'ay',
          'yil' => 'yıl',
          _ => '',
        }}',
      'dosya_ara' || 'dosyalar' => '${args['ifade'] ?? ''}',
      'uyap_guncelle' => '${args['kapsam'] ?? ''}',
      _ => '',
    }.trim();
    return [
      done ? past : now,
      if (what.isNotEmpty && what != 'm.') what,
    ].join(' · ');
  }

  /// What the step looked at, as the lawyer counts them under an answer:
  /// "mevzuat", "karar", "evrak", "dosya", "ajanda"; empty for the rest.
  String get kind => switch (tool) {
    'mevzuat_madde' ||
    'mevzuat_icindekiler' ||
    'mevzuat_ara' ||
    'mevzuat_toplu' ||
    'mevzuat_belge_ara' ||
    'mevzuat_belge_getir' => 'mevzuat',
    'karar_ara' ||
    'karar_getir' ||
    'emsal_ara' ||
    'emsal_getir' ||
    'kunye_dogrula' ||
    'kurul_karar_ara' ||
    'kurul_karar_getir' => 'karar',
    'doktrin_ara' || 'doktrin_getir' => 'doktrin',
    'evrak_oku' => 'evrak',
    'dosya_bilgisi' ||
    'dosya_evraklari' ||
    'dosya_hafizasi' ||
    'dosya_ara' ||
    'dosya_sec' ||
    'dosyalar' => 'dosya',
    'ajanda' || 'tebligatlar' || 'uyap_bildirimleri' => 'ajanda',
    _ => '',
  };

  static const _labels = {
    'mevzuat_madde': ('Kanun maddesi okunuyor', 'Kanun maddesi okundu'),
    'mevzuat_toplu': ('Kanun maddeleri okunuyor', 'Kanun maddeleri okundu'),
    'mevzuat_belge_ara': (
      'Yönetmelik ve tebliğ aranıyor',
      'Yönetmelik ve tebliğ arandı',
    ),
    'mevzuat_belge_getir': (
      'Yönetmelik ya da tebliğ okunuyor',
      'Yönetmelik ya da tebliğ okundu',
    ),
    'sure_hesapla': ('Son gün hesaplanıyor', 'Son gün hesaplandı'),
    'ceza_hesapla': ('Ceza hesaplanıyor', 'Ceza hesaplandı'),
    'doktrin_ara': ('Doktrin aranıyor', 'Doktrin arandı'),
    'kurul_karar_ara': ('Kurul kararı aranıyor', 'Kurul kararı arandı'),
    'kurul_karar_getir': ('Kurul kararı okunuyor', 'Kurul kararı okundu'),
    'emsal_ara': ('UYAP Emsal’de aranıyor', 'UYAP Emsal’de arandı'),
    'emsal_getir': ('Kararın metni okunuyor', 'Kararın metni okundu'),
    'kunye_dogrula': ('Künye iki kaynakta denetleniyor', 'Künye denetlendi'),
    'doktrin_getir': ('Doktrin okunuyor', 'Doktrin okundu'),
    'mevzuat_icindekiler': (
      'Kanunun içindekiler okunuyor',
      'Kanunun içindekiler okundu',
    ),
    'mevzuat_ara': ('Kanun aranıyor', 'Kanun arandı'),
    'karar_ara': ('Karar arşivi aranıyor', 'Karar arşivi arandı'),
    'karar_getir': ('Kararın metni okunuyor', 'Kararın metni okundu'),
    'atif_dogrula': ('Atıflar denetleniyor', 'Atıflar denetlendi'),
    'dosya_bilgisi': (
      'Dosyanın bilgileri okunuyor',
      'Dosyanın bilgileri okundu',
    ),
    'dosya_evraklari': ('Evrak listesi okunuyor', 'Evrak listesi okundu'),
    'evrak_oku': ('Evrak okunuyor', 'Evrak okundu'),
    'evrak_indir': ('Evrak indirme isteniyor', 'Evrak indirme istendi'),
    'dosya_hafizasi': ('Dosya hafızası okunuyor', 'Dosya hafızası okundu'),
    'bulgu_oner': ('Bulgular hazırlanıyor', 'Bulgular hazırlandı'),
    'taslak_oner': ('Belge hazırlanıyor', 'Belge hazırlandı'),
    'dosya_ara': ('Dosya aranıyor', 'Dosya arandı'),
    'dosya_sec': ('Dosya bağlanıyor', 'Dosya bağlandı'),
    'ajanda': ('Ajanda okunuyor', 'Ajanda okundu'),
    'tebligatlar': ('Tebligatlar okunuyor', 'Tebligatlar okundu'),
    'uyap_bildirimleri': (
      'UYAP bildirimleri okunuyor',
      'UYAP bildirimleri okundu',
    ),
    'dosyalar': ('Dosya listesi okunuyor', 'Dosya listesi okundu'),
    'uyap_baglantilari': (
      'UYAP bağlantıları okunuyor',
      'UYAP bağlantıları okundu',
    ),
    'uyap_guncelle': ('UYAP’tan güncelleniyor', 'UYAP’tan güncellendi'),
  };
}

class AiThought extends AiEvent {
  const AiThought(this.text);
  final String text;
}

/// The answer's text as it comes; [restart] when a new message begins
/// (what came before was a remark on the way).
class AiWriting extends AiEvent {
  const AiWriting(this.text, {this.restart = false});
  final String text;

  /// A new message of the program's begins: what follows is a paragraph
  /// apart from what it wrote before.
  final bool restart;
}

/// All that a program writes to the lawyer in one turn, every step of it:
/// what it writes between its tools is part of the answer, as it is in the
/// program's own window, a paragraph apart. The program's result is only its
/// last message; the analysis written before a closing tool (atif_dogrula,
/// taslak_oner) would otherwise be lost to the lawyer.
class AiSpoken {
  final _text = StringBuffer();
  var _apart = false;

  bool get isEmpty => _text.isEmpty;
  bool get isNotEmpty => _text.isNotEmpty;

  void hear(AiWriting e) {
    if (e.restart && _text.isNotEmpty) _apart = true;
    if (e.text.isEmpty) return;
    var text = e.text;
    if (_apart) {
      // The blank line only once new text comes: steps of tools alone
      // leave no empty lines behind.
      _apart = false;
      final now = _text.toString();
      final ends = RegExp(r'\n*$').stringMatch(now)!.length;
      if (ends < 2) _text.write('\n' * (2 - ends));
      text = text.replaceFirst(RegExp(r'^\n+'), '');
    }
    _text.write(text);
  }

  void clear() {
    _text.clear();
    _apart = false;
  }

  /// The answer: all it wrote, when that ends in [last], the program's own
  /// final message; else [last] (it wrote some of it elsewhere).
  String answer(String last) {
    final whole = _text.toString().trim();
    final end = last.trim();
    if (end.isEmpty) return whole;
    String same(String s) => s.replaceAll(RegExp(r'\s+'), ' ');
    return whole.length > end.length && same(whole).endsWith(same(end))
        ? whole
        : end;
  }

  @override
  String toString() => _text.toString();
}

/// A program on the phone (Atölye) asks before it uses a tool of its own:
/// the lawyer answers with [answer] ("izin", "hep" or "red").
class AiApproval extends AiEvent {
  const AiApproval(
    this.id,
    this.tool,
    this.summary, {
    this.reason = '',
    required this.answer,
  });
  final String id, tool, summary, reason;
  final Future<void> Function(String decision) answer;
}

/// The ask [id] closed, answered or let go.
class AiApprovalClosed extends AiEvent {
  const AiApprovalClosed(this.id);
  final String id;
}

/// How much of the lawyer's allowance with the program is used, as the
/// program itself says on the way: by window ("five_hour", "seven_day"),
/// each from 0 to 1.
class AiQuota extends AiEvent {
  const AiQuota(this.used, {this.resets = const {}});
  final Map<String, double> used;

  /// When each window starts again, where the program says.
  final Map<String, DateTime> resets;

  /// The fullest window, as the lawyer reads it: "Haftalık %42".
  String? get label {
    if (used.isEmpty) return null;
    final most = used.entries.reduce((a, b) => b.value > a.value ? b : a);
    final name = switch (most.key) {
      'five_hour' => '5 saatlik',
      'seven_day' => 'Haftalık',
      _ => 'Kullanım',
    };
    return '$name %${(most.value * 100).round()}';
  }

  /// The fullest window's share, from 0 to 1.
  double get most =>
      used.values.fold<double>(0, (a, b) => b > a ? b : a).clamp(0.0, 1.0);
}

/// One line of a program's output read for its events.
abstract final class AiEvents {
  static const _prefix = 'mcp__folio__';

  static String _tool(String name) =>
      name.startsWith(_prefix) ? name.substring(_prefix.length) : name;

  static Map<String, Object?> _map(Object? v) =>
      v is Map ? v.cast<String, Object?>() : const {};

  /// Claude Code's stream-json line.
  static List<AiEvent> claude(String line) {
    final e = _decode(line);
    if (e == null) return const [];
    switch (e['type']) {
      case 'rate_limit_event':
        final windows = _map(_map(e['rate_limit_info'])['unifiedWindows']);
        final used = {
          for (final w in windows.entries)
            if (_map(w.value)['utilization'] case final num u)
              w.key: u.toDouble(),
        };
        final resets = {
          for (final w in windows.entries)
            if (_map(w.value)['resetsAt'] case final num at)
              w.key: DateTime.fromMillisecondsSinceEpoch(
                // Seconds, as Claude Code writes them.
                (at < 1e12 ? at * 1000 : at).toInt(),
              ),
        };
        return used.isEmpty ? const [] : [AiQuota(used, resets: resets)];
      case 'stream_event':
        final ev = _map(e['event']);
        switch (ev['type']) {
          case 'message_start':
            return const [AiWriting('', restart: true)];
          case 'content_block_start':
            final block = _map(ev['content_block']);
            if (block['type'] == 'tool_use') {
              return [AiStep('${block['id']}', _tool('${block['name']}'))];
            }
          case 'content_block_delta':
            final d = _map(ev['delta']);
            if (d['type'] == 'text_delta') return [AiWriting('${d['text']}')];
            if (d['type'] == 'thinking_delta') {
              return [AiThought('${d['thinking']}')];
            }
        }
      case 'assistant':
        return [
          for (final c in (_map(e['message'])['content'] as List? ?? const []))
            if (c is Map && c['type'] == 'tool_use')
              AiStep(
                '${c['id']}',
                _tool('${c['name']}'),
                args: _map(c['input']),
              ),
        ];
      case 'user':
        return [
          for (final c in (_map(e['message'])['content'] as List? ?? const []))
            if (c is Map && c['type'] == 'tool_result')
              AiStep('${c['tool_use_id']}', '', done: true),
        ];
    }
    return const [];
  }

  /// Codex's --json line.
  static List<AiEvent> codex(String line) {
    final e = _decode(line);
    if (e == null) return const [];
    final item = _map(e['item']);
    switch ((e['type'], item['type'])) {
      case ('item.started', 'mcp_tool_call'):
        return [
          AiStep(
            '${item['id']}',
            '${item['tool']}',
            args: _map(item['arguments']),
          ),
        ];
      case ('item.completed', 'mcp_tool_call'):
        return [
          AiStep(
            '${item['id']}',
            '${item['tool']}',
            args: _map(item['arguments']),
            done: true,
          ),
        ];
      case ('item.completed', 'agent_message'):
        // Each of its messages part of the answer, the last one too.
        final text = '${item['text'] ?? ''}'.trim();
        return text.isEmpty
            ? const []
            : [const AiWriting('', restart: true), AiWriting(text)];
      case ('item.completed', 'reasoning'):
        final text = '${item['text'] ?? ''}'.trim();
        return text.isEmpty ? const [] : [AiThought('$text\n\n')];
    }
    return const [];
  }

  /// Antigravity's stream-json line.
  static List<AiEvent> antigravity(String line) {
    final e = _decode(line);
    if (e == null || e['event'] != 'step_update') return const [];
    final step = _map(e['step_update']);
    if (step['tool_name'] != 'call_mcp_tool') return const [];
    final info = _map(_map(step['tool_info'])['parameters']);
    if (info['ServerName'] != 'folio') return const [];
    return [
      AiStep(
        '${step['step_index']}',
        '${info['ToolName']}',
        args: _map(info['Arguments']),
        done: step['state'] == 'DONE',
      ),
    ];
  }

  static Map<String, Object?>? _decode(String line) {
    if (!line.startsWith('{')) return null;
    try {
      final e = jsonDecode(line);
      return e is Map ? e.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }
}
