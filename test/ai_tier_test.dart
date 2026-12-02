import 'package:evrak_convert/services/ai/ai_assistant.dart';
import 'package:evrak_convert/services/ai/ai_prompts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the deep tier: the most each program takes, the strong model', () {
    expect(AiTier.deep.effortFor(AiProvider.claude), 'max');
    expect(AiTier.deep.effortFor(AiProvider.anthropic), 'max');
    expect(AiTier.deep.effortFor(AiProvider.atolyeClaude), 'max');
    expect(AiTier.deep.effortFor(AiProvider.codex), 'xhigh');
    expect(AiTier.deep.effortFor(AiProvider.groq), 'high');
    expect(AiTier.deep.effortFor(AiProvider.gemini), 'high');
    expect(AiTier.strong.effortFor(AiProvider.claude), 'high');
    for (final p in AiProvider.values) {
      expect(p.defaultModel(AiTier.deep), p.defaultModel(AiTier.strong));
    }
    const s = AiSettings(models: {'claude.strong': 'opus[1m]'});
    expect(s.modelFor(AiProvider.claude, AiTier.deep), 'opus[1m]');
  });
}
