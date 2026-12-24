import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta/meta.dart';

import '../../../common/utils/platform.dart';
import '../../../document/attribute.dart';
import 'editor_keyboard_shortcut_actions.dart';

final _isDesktopMacOS = isMacOS;

@internal
// FOLIO PATCH: only the keys whose result a document can keep. Taken out:
// inline code, code block, quote, check list and headings 4 to 6, none of
// which is written to a UDF (Ctrl+Shift+C, a copy to anyone who also uses a
// terminal, turned the paragraph into a check list); Ctrl+G, which is a
// picture's key here and "find next" elsewhere; Ctrl+Up and Ctrl+Down, which
// go a paragraph as in Word.
Map<SingleActivator, Intent> defaultSinlgeActivatorIntents() {
  return {
    const SingleActivator(
      LogicalKeyboardKey.escape,
    ): const HideSelectionToolbarIntent(),
    SingleActivator(
      LogicalKeyboardKey.keyZ,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const UndoTextIntent(SelectionChangedCause.keyboard),
    SingleActivator(
      LogicalKeyboardKey.keyY,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const RedoTextIntent(SelectionChangedCause.keyboard),

    // Selection formatting.
    SingleActivator(
      LogicalKeyboardKey.keyB,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const ToggleTextStyleIntent(Attribute.bold),
    SingleActivator(
      LogicalKeyboardKey.keyU,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const ToggleTextStyleIntent(Attribute.underline),
    SingleActivator(
      LogicalKeyboardKey.keyI,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const ToggleTextStyleIntent(Attribute.italic),
    SingleActivator(
      LogicalKeyboardKey.keyS,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
      shift: true,
    ): const ToggleTextStyleIntent(Attribute.strikeThrough),
    SingleActivator(
      LogicalKeyboardKey.keyK,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const QuillEditorApplyLinkIntent(),

    // Lists
    SingleActivator(
      LogicalKeyboardKey.keyL,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
      shift: true,
    ): const ToggleTextStyleIntent(Attribute.ul),
    SingleActivator(
      LogicalKeyboardKey.keyO,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
      shift: true,
    ): const ToggleTextStyleIntent(Attribute.ol),

    // Indents
    SingleActivator(
      LogicalKeyboardKey.keyM,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const IndentSelectionIntent(true),
    SingleActivator(
      LogicalKeyboardKey.keyM,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
      shift: true,
    ): const IndentSelectionIntent(false),

    // Headers
    SingleActivator(
      LogicalKeyboardKey.digit1,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const QuillEditorApplyHeaderIntent(Attribute.h1),
    SingleActivator(
      LogicalKeyboardKey.digit2,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const QuillEditorApplyHeaderIntent(Attribute.h2),
    SingleActivator(
      LogicalKeyboardKey.digit3,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const QuillEditorApplyHeaderIntent(Attribute.h3),
    SingleActivator(
      LogicalKeyboardKey.digit0,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const QuillEditorApplyHeaderIntent(Attribute.header),

    SingleActivator(
      LogicalKeyboardKey.keyF,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const OpenSearchIntent(),

    // By paragraphs. Flutter binds these with Shift only; macOS has its own.
    if (!_isDesktopMacOS) ...{
      const SingleActivator(LogicalKeyboardKey.arrowUp, control: true):
          const ExtendSelectionToNextParagraphBoundaryIntent(
              forward: false, collapseSelection: true),
      const SingleActivator(LogicalKeyboardKey.arrowDown, control: true):
          const ExtendSelectionToNextParagraphBoundaryIntent(
              forward: true, collapseSelection: true),
    },
    SingleActivator(
      LogicalKeyboardKey.pageUp,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const ScrollIntent(
        direction: AxisDirection.up, type: ScrollIncrementType.page),
    SingleActivator(
      LogicalKeyboardKey.pageDown,
      control: !_isDesktopMacOS,
      meta: _isDesktopMacOS,
    ): const ScrollIntent(
        direction: AxisDirection.down, type: ScrollIncrementType.page),
  };
}
