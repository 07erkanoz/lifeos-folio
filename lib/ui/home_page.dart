import 'agenda/agenda_page.dart';
import 'agenda/channel_bar.dart';
import 'agenda/mobile_connect.dart';
import 'agenda/uets_connect.dart';
import 'agenda/uets_page.dart';
import 'agenda/uyap_notices_page.dart';
import '../services/office/office_inbox.dart';
import '../services/editor/profile_autofill.dart' show profileTc;
import '../services/security/app_lock.dart';
import '../services/sync/folder_sync.dart';
import '../services/sync/own_remote.dart';
import '../services/sync/own_sync.dart';
import '../services/office/office_network.dart';
import '../services/office/office_notices.dart';
import '../services/platform/app_edition.dart';
import '../services/platform/system_notices.dart';
import '../services/portal/background_notices.dart';
import '../services/portal/uyap_notice_alerts.dart';
import '../services/portal/observed.dart' show caseKey;
import '../services/portal/portal_case.dart';
import '../services/portal/portal_channel.dart';
import '../services/portal/portal_database.dart';
import '../services/portal/portal_sync.dart';

import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureState, DisplayFeatureType;

import '../services/platform/editor_window.dart';
import '../services/uyap/uyap_case_links.dart';
import '../services/uyap/uyap_case_store.dart';
import '../services/legal/legal_terms.dart' show lowerTr;
import '../services/portal/briefing.dart';
import '../services/portal/case_record_facts.dart';
import '../services/portal/portal_deadline.dart';
import '../services/clients/client.dart';
import 'clients/client_message_dialog.dart';
import 'desktop/briefing_board.dart';
import 'portfolio/portfolio_rows.dart' show splitParties, titleName;
import '../services/uyap/uyap_library.dart';
import '../services/speech/speech_session.dart';
import '../services/platform/document_intents.dart';
import '../services/ai/ai_assistant.dart';
import '../services/ai/ai_atolye.dart';
import 'ai/ai_panel.dart';
import 'ai/ai_page.dart';
import '../services/ai/ai_relay.dart';
import '../services/ai/ai_external.dart';
import '../services/voice/ajan_bridge.dart';
import '../services/platform/agenda_launch.dart';
import '../services/platform/lifeos_profile.dart';
import '../services/platform/document_launch.dart';
import '../services/platform/platform_capabilities.dart';
import '../services/editor/document_lock.dart';
import '../services/editor/editor_drafts.dart';
import '../services/editor/text_anchor.dart';
import '../services/editor/document_history.dart';
import 'widgets/document_history_dialog.dart';
import 'widgets/document_versions_window.dart';
import 'widgets/draft_prompts.dart' show draftDate;
import 'mobile/phone_folder_picker.dart';
import 'widgets/notice.dart';
import 'widgets/save_folder_sheet.dart';
import '../services/platform/phone_document_save.dart';
import 'widgets/print_screen.dart';
import 'widgets/new_document_dialog.dart';
import 'widgets/speech_actions.dart';
import 'widgets/speech_bar.dart';
import 'widgets/document_actions_dialog.dart';
import 'widgets/spreadsheet_editor.dart';
import 'widgets/spreadsheet_viewer.dart';
import 'widgets/hover_document_preview.dart';
import 'portfolio/case_detail_page.dart';
import 'portfolio/portfolio_page.dart';
import 'portfolio/uyap_setup_dialog.dart';
import 'search/global_search.dart';
import 'search/global_search_page.dart';
import 'desktop/desktop_home.dart';
import 'help/help_button.dart';
import 'widgets/editor_ribbon.dart';
import 'widgets/desktop_frame.dart' show DesktopFrame, windowFullScreen;
import 'library/search_controls.dart';
import 'library/collapsing_overview.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../services/platform/file_actions.dart';
import 'office/inbox_page.dart';
import 'sync/sync_page.dart';
import 'office/send_to_office.dart';
import 'office/office_network_page.dart';
import 'office/office_offer_dialog.dart';
import 'office/office_pairing_dialog.dart';
import 'office/messages_page.dart';
import '../services/uyap/uyap_web_service.dart' show UyapWebService;
import '../services/portal/agenda_reminders.dart';
import '../services/portal/lifeos_agenda.dart';
import '../services/hat/hat_bridge.dart';
import '../services/platform/folder_zip.dart';
import 'cash/cash_page.dart';
import 'live/live_document_page.dart';
import 'live/live_invite_dialogs.dart';
import 'live/live_remote_dialogs.dart';
import 'live/live_hub.dart';
import '../services/live/live_share.dart';
import '../services/live/live_links.dart';
import 'clients/clients_page.dart';
import 'office/tasks_page.dart';
import 'widgets/share_as.dart';
import 'widgets/share_document_dialog.dart';
import 'widgets/shortcuts_dialog.dart';

import '../models/evrak_file.dart';
import '../services/library/file_library.dart';
import '../services/library/recent_documents.dart';
import '../services/update/update_check.dart';
import 'widgets/update_card.dart';
import '../services/platform/document_scan.dart';
import 'mobile/document_home.dart';
import 'mobile/mobile_briefing.dart';
import 'mobile/mobile_drawer.dart';
import 'mobile/mobile_gallery.dart';
import 'mobile/photo_editor.dart';
import 'mobile/photo_viewer.dart';
import 'settings/settings_page.dart';
import 'mobile/scroll_chrome.dart';
import 'widgets/uyap_connect_view.dart';
import 'mobile/profile_from_uyap.dart';
import '../services/editor/lawyer_profile.dart';
import '../services/uyap/uyap_mobile_api.dart';
import '../services/search/library_controller.dart';
import '../services/convert/converter_service.dart';
import '../services/pdf/pdf_service.dart';
import '../services/tiff/tiff_service.dart';
import 'library/index_status_dialog.dart';
import 'library/library_sidebar.dart';
import 'mobile/mobile_settings_page.dart' show ArchiveFoldersPage;
import 'library/gallery_view.dart';
import 'library/search_results.dart';
import 'theme/theme_controller.dart';
import 'widgets/convert_dialog.dart';
import 'widgets/transition_pane.dart';
import 'widgets/plain_text_editor.dart';
import 'widgets/signing_dialog.dart';
import 'widgets/data_preview_widget.dart';
import 'widgets/document_preview_widget.dart';
import 'widgets/drop_zone.dart';
import 'widgets/editor_file_menu.dart';
import 'widgets/editor_widget.dart';
import 'widgets/uyap_operations_dialog.dart';
import 'widgets/image_viewer_widget.dart';
import 'widgets/optimize_dialog.dart';
import 'widgets/pdf_viewer_widget.dart';
import 'widgets/tiff_viewer_widget.dart';
import 'widgets/folio_select.dart';
import 'theme/folio_palette.dart';

class HomePage extends StatefulWidget {
  final List<String> initialPaths;
  final bool initialEdit;

  /// Started with `--ajanda`: the agenda, at its record if it names one.
  final AgendaLaunch? initialAgenda;
  final Stream<List<String>>? desktopLaunches;
  final LibraryController? library;
  final ThemeController appearance;
  final EditorDrafts? drafts;
  final VoidCallback? onEscape;

  /// The window taken for a phone's or a tablet's, which it is not where
  /// the tests run.
  @visibleForTesting
  static bool handheldForTest = false;

  const HomePage({
    super.key,
    this.initialPaths = const [],
    this.initialEdit = false,
    this.initialAgenda,
    this.desktopLaunches,
    this.library,
    required this.appearance,
    this.drafts,
    this.onEscape,
  });
  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final List<EvrakFile> _files = [];
  final _recentDocuments = RecentDocuments();
  bool _mobileArchive = false;
  Future<void> _rememberFiles(List<String> paths) async {
    final files = _files.where((file) => paths.contains(file.path)).toList();
    await _recentDocuments.remember(files);
    if (mounted) setState(() {});
  }

  /// The editor's Dosya menu. A document picked there opens in the editor
  /// too, except a PDF, which is read first: editing one converts it.
  EditorFileHost get _editorFileHost => EditorFileHost(
    onNew: () => unawaited(_newDocument()),
    onOpen: () => unawaited(_openFromEditor()),
    recent: () => _recentDocuments.files,
    onOpenRecent: (file) => unawaited(_openRecent(file, edit: _editsAt(file))),
    onRecovery: () => unawaited(_openRecovery()),
  );

  static bool _editsAt(EvrakFile file) =>
      file.format.canEdit && file.format != EvrakFormat.pdf;

  Future<void> _openFromEditor() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Belge aç',
      type: FileType.custom,
      allowedExtensions: EvrakFormat.supportedExtensions,
    );
    final path = result?.files.single.path;
    if (!mounted || path == null) return;
    await _addFiles([path], edit: _editsAt(EvrakFile.fromPath(path)));
  }

  Future<void> _openRecent(EvrakFile file, {bool edit = false}) async {
    if (!await File(file.path).exists()) {
      await _recentDocuments.remove(file.path);
      if (mounted) {
        setState(() {});
        showNotice(
          context,
          'Belge taşınmış veya kaldırılmış',
          detail: 'Dosyadan yeniden açabilirsiniz.',
        );
      }
      return;
    }
    await _addFiles([file.path], index: false, external: true, edit: edit);
  }

  /// Camera to PDF: the saved scan opens at once, and joins Son açılanlar;
  /// then it is offered to the person's computer ([offerSendAfterScan]).
  Future<void> _scanToPdf() async {
    try {
      final path = await DocumentScan.toPdf();
      if (path == null || !mounted) return;
      await _addFiles([path], index: false, external: true);
      // Straight on to the computer, when it is on Folio's network.
      if (mounted) offerSendAfterScan(context, path);
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Tarama yapılamadı',
          detail: e.toString().replaceFirst('Bad state: ', ''),
          kind: NoticeKind.error,
        );
      }
    }
  }

  /// A newer Folio has been published: a card at the window's foot, on
  /// the right on a computer, across on a phone, until the reader chooses.
  /// "Sonra" puts it away; the settings keep it at their top.
  OverlayEntry? _updateCard;

  void _updateAvailable() {
    _updateCard?.remove();
    _updateCard = null;
    if (!mounted) return;
    final update = UpdateCheck.instance.available.value;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (update == null || overlay == null) return;
    void later() {
      _updateCard?.remove();
      _updateCard = null;
      UpdateCheck.instance.later();
    }

    _updateCard = OverlayEntry(
      builder: (context) {
        final phone = MediaQuery.sizeOf(context).width < 700;
        return Positioned(
          right: 16,
          left: phone ? 16 : null,
          // The SafeArea below keeps it clear of the home bar; adding it
          // here too lifted the card twice as far.
          bottom: 16,
          child: SafeArea(
            top: false,
            child: SizedBox(
              width: phone ? null : 400,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                builder: (context, v, child) => Opacity(
                  opacity: v,
                  child: Transform.translate(
                    offset: Offset(0, (1 - v) * 24),
                    child: child,
                  ),
                ),
                child: UpdateCard(
                  update: update,
                  onLater: later,
                  floating: true,
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_updateCard!);
  }

  void _openMobileArchive() => setState(() {
    if (_group == 'home') _group = 'all';
    _showLibrary = true;
    _mobileArchive = true;
  });
  Widget _mobileHome() => MobileDocumentHome(
    recent: _recentDocuments.files,
    onOpen: _pickFiles,
    onNew: _newDocument,
    onArchive: _openMobileArchive,
    onGallery: () async {
      await _selectGroup('images');
      _galleryFromHome = true;
    },
    onScan: DocumentScan.available ? () => unawaited(_scanToPdf()) : null,
    onLive: () => unawaited(_liveHub()),
    onRecovery: _openRecovery,
    recoveryCount: _recoveryCount,
    onRecent: _openRecent,
    onShare: (file) => _previewAction('share', file),
    agendaToday: _agendaToday,
    deadlinesToday: _deadlinesToday,
    uetsUnread: _uetsUnread,
    uyapCases: _portfolioOpen ?? _uyapCases.length,
    uyapFresh: _uyapCases.fold(0, (sum, c) => sum + c.$1.fresh.length),
    name: _lawyerName,
    briefing: MobileBriefing(
      office: _office,
      handlers: _briefing,
      channels: PortalSync.started == null
          ? null
          : const PortalChannelBar(phone: true),
      onAgenda: () => unawaited(_selectGroup('agenda')),
      onDevices: () => unawaited(_selectGroup('senkron')),
      onRefresh: () => unawaited(_countAgenda()),
    ),
    onAgenda: () => unawaited(_selectGroup('agenda')),
    onUets: () => unawaited(_selectGroup('uets')),
    onUyap: () => unawaited(_selectGroup('uyap')),
  );
  final _intents = DocumentIntents();
  StreamSubscription<List<String>>? _incoming;
  StreamSubscription<List<String>>? _desktopIncoming;
  StreamSubscription<void>? _folderChanges;
  Timer? _mobileRefresh;
  Timer? _folderDebounce;
  final _openedEditors = <String>{};

  /// Each kept editor's file as it last read or wrote it: changed on disk
  /// since (a folder kept in step, another program), an editor with nothing
  /// unsaved is made anew on the way back in, not left to save its old text
  /// over the new.
  final _editorStamps = <String, (DateTime, int)?>{};

  /// Counted up to make a kept editor anew.
  final _editorGenerations = <String, int>{};

  static (DateTime, int)? _stampOf(String path) {
    try {
      final stat = File(path).statSync();
      if (stat.type == FileSystemEntityType.notFound) return null;
      return (stat.modified, stat.size);
    } catch (_) {
      return null;
    }
  }

  late final EditorDrafts _drafts = widget.drafts ?? EditorDrafts();
  int _newDocumentVersion = 0;
  EvrakFormat _newFormat = EvrakFormat.udf;

  /// The UYAP case the new document is written for, when begun from its page.
  UyapCaseLink? _newCase;
  bool _choosingNewDocument = false;
  String get _newTitle =>
      _newRecovery?.name ?? 'Yeni belge.${_newFormat.defaultExtension}';
  DocumentRevision? _newRecovery;
  String? _recoverySource;
  int _recoveryCount = 0;

  /// Counts the drafts waiting to be recovered, for the badge on the restore
  /// button. Only the badge: a notice for them at every start sat along the
  /// bottom of the window and, carrying a button, never went away.
  Future<void> _checkRecovery() async {
    try {
      final entries = await DocumentHistory.instance.recoveries();
      if (mounted) setState(() => _recoveryCount = entries.length);
    } catch (_) {
      /* Opening documents must work even if local history is unavailable. */
    }
  }

  Future<void> _openRecovery() async {
    final entry = await showRecoverableDrafts(context);
    if (!mounted) return;
    if (entry == null) {
      await _checkRecovery();
      return;
    }
    if (!await _leaveEditor()) return;
    final path = entry.sourcePath;
    final exists = path != null && await File(path).exists();
    if (!mounted) return;
    setState(() {
      // An editor still holding the file's saved text would write it back
      // over the recovered draft on its next save.
      if (exists) {
        final open = _files.where((f) => f.path == path).firstOrNull;
        if (open == null || !_fileDraft(open).hasChanges) {
          _openedEditors.remove(path);
          if (_selectedFile?.path == path) _isEditorMode = false;
        }
      }
      _newDocumentVersion++;
      _newRecovery = entry;
      _recoverySource = exists ? path : null;
      _editorPanelsVisible = false;
      _newEditorOpened = true;
      _isNewDocument = true;
      _showLibrary = false;
    });
  }

  final _viewerRevision = <String, int>{};

  /// The page each document was left on, for as long as the app is open.
  ///
  /// Going into the editor and back keeps the place by itself, since the
  /// preview stays in the tree. Reading another document does not: its
  /// viewer is the one being shown, and the first came back at page one.
  final _readingPage = <String, int>{};
  EditorDraft _fileDraft(EvrakFile file) => _drafts.draft(file.path, file.name);

  /// Where [file] is now: the name it was saved under from the editor, which
  /// "Farklı kaydet" moves the editor on to, or where it was opened from.
  String _shownPath(EvrakFile file) {
    if (!_isEditorMode) return file.path;
    final saved = _fileDraft(file).savedPath?.call();
    return saved == null || saved.isEmpty ? file.path : saved;
  }

  EditorDraft get _newDraft =>
      _drafts.draft('new-$_newDocumentVersion', _newTitle);
  EditorDraft? get _activeDraft => _showLibrary
      ? null
      : _isNewDocument
      ? _newDraft
      : _isEditorMode && _selectedFile != null
      ? _fileDraft(_selectedFile!)
      : null;
  Future<bool> _leaveEditor() async {
    final draft = _activeDraft;
    return (draft == null || await _drafts.confirm(context, only: draft)) &&
        mounted;
  }

  /// A document opened over the page, and whether the page is seen.
  @visibleForTesting
  Future<void> openPaths(List<String> paths) => _addFiles(paths, index: false);
  @visibleForTesting
  bool get showsLibrary => _showLibrary;

  Future<void> _goLibrary() async {
    if (!await _leaveEditor()) return;
    _stopPreviewSpeech();
    _setFullScreen(false);
    // A phone goes back to its first page, a wide window to the page the
    // document was opened from; folded or unfolded after, it is still that.
    if (_phone) {
      _goHome();
    } else {
      setState(() {
        _showLibrary = true;
        _mobileArchive = _group != 'home';
      });
    }
    unawaited(_checkRecovery());
  }

  /// A normal tray activation changes the visible screen only. Editors stay
  /// mounted with their drafts; native close still uses the shared save guard.
  /// A Mac's app menu, Ayarlar… (⌘,): the settings, as the sidebar's.
  void showSettings() {
    if (_group != 'ayarlar') _openSettings();
  }

  void showHomeFromTray() {
    if (!mounted) return;
    HoverDocumentPreview.dismissActive();
    _searchController.clear();
    // Coming back to the homepage has to clear the workspace as well.
    // `_showLibrary` only governs the side panel: the document area keeps
    // drawing whatever is selected, so the file that was being read reappeared
    // beside the archive every time the window came back from the tray.
    //
    // Unsaved work is the exception. Dropping the selection unmounts the
    // editor, and an unmounted editor detaches its draft callbacks, so the
    // pending changes would go without anything being asked.
    // Not `_activeDraft`: that reports nothing while the side panel is open,
    // and an editor can be on screen beside it.
    final open = _isNewDocument
        ? _newDraft
        : _isEditorMode && _selectedFile != null
        ? _fileDraft(_selectedFile!)
        : null;
    final unsaved = open?.hasChanges ?? false;
    setState(() {
      _showLibrary = true;
      _mobileArchive = false;
      _group = 'all';
      if (!unsaved) {
        _selectedIndex = -1;
        _isEditorMode = false;
        _isNewDocument = false;
        _previewExpanded = false;
      }
    });
    _library.setQuery('');
    _library.filter(clearFolder: true, types: const [], ordering: 'relevance');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showLibrary) _searchFocus.requestFocus();
    });
  }

  void _saved(String path) {
    if (!mounted) return;
    if (File(path).existsSync()) {
      unawaited(_recentDocuments.remember([EvrakFile.fromPath(path)]));
    }
    setState(() {
      _viewerRevision[path] = (_viewerRevision[path] ?? 0) + 1;
      // What the editor now holds is what is on disk.
      _editorStamps[path] = _stampOf(path);
      if (_isNewDocument) _openedEditors.remove(path);
      final index = _files.indexWhere((file) => file.path == path);
      if (index >= 0 && File(path).existsSync()) {
        _files[index] = EvrakFile.fromPath(path);
      }
    });
  }

  Future<void> _signed(String path) async {
    if (!mounted) return;
    _saved(path);
    setState(() {
      _openedEditors.remove(path);
      _isEditorMode = false;
    });
    await _addFiles([path], index: false);
    await _library.updatePaths([path]);
    if (!mounted) return;
    if (PhoneSaveFolder.available) {
      await _signedToFolder(path);
    } else if (Platform.isIOS) {
      await _signedToFiles(path);
    }
  }

  /// An iPhone: the signed document into Folio's folder the Files app shows.
  Future<void> _signedToFiles(String path) async {
    try {
      final shown = await PhoneDocumentSave.keepSignedInFiles(path);
      if (!mounted) return;
      showNotice(
        context,
        'İmzalandı ve kaydedildi',
        detail: 'Dosyalar › $shown',
        kind: NoticeKind.success,
      );
    } catch (e) {
      if (!mounted) return;
      showNotice(
        context,
        'İmzalı belge Dosyalar’a kaydedilemedi',
        detail: '$e',
        kind: NoticeKind.error,
      );
    }
  }

  /// A phone: [file] as it is, its signature kept, into a folder of the
  /// lawyer's: the save folder on Android (another place by the notice's
  /// button), the Files screen on an iPhone.
  Future<void> _saveCopy(EvrakFile file) async {
    final name = p.basename(file.path);
    final List<int> bytes;
    try {
      bytes = await File(file.path).readAsBytes();
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Belge okunamadı',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
      return;
    }
    Future<void> elsewhere() async {
      final saved = await PhoneDocumentSave.save(fileName: name, bytes: bytes);
      if (saved != null && mounted) {
        showNotice(context, 'Kaydedildi', kind: NoticeKind.success);
      }
    }

    if (!PhoneSaveFolder.available) {
      await elsewhere();
      return;
    }
    if (!mounted) return;
    final folder = await ensureSaveFolder(context);
    if (folder == null || !mounted) return;
    try {
      final saved = await PhoneDocumentSave.saveToFolder(
        fileName: name,
        bytes: bytes,
        folder: folder,
      );
      if (!mounted) return;
      showNotice(
        context,
        'Kaydedildi',
        detail: saved.shown,
        kind: NoticeKind.success,
        actionLabel: 'Başka yere kaydet',
        onAction: () => unawaited(elsewhere()),
      );
    } catch (e) {
      if (!mounted) return;
      showNotice(
        context,
        'Klasöre kaydedilemedi',
        detail: '$e'.replaceFirst('Bad state: ', ''),
        kind: NoticeKind.error,
      );
    }
  }

  /// On a phone the signature is put on Folio's own copy, out of the file
  /// manager's sight: the signed document is written into the save folder
  /// too, as it is (21 Ekim 2026).
  Future<void> _signedToFolder(String path) async {
    final folder = await ensureSaveFolder(context);
    if (!mounted) return;
    if (folder == null) {
      showNotice(
        context,
        'İmzalandı',
        detail:
            'Kayıt klasörü seçilmedi; imzalı belge Folio’da duruyor. '
            'Paylaş ile dışarı aktarabilirsiniz.',
      );
      return;
    }
    try {
      final saved = await PhoneDocumentSave.saveToFolder(
        fileName: p.basename(path),
        bytes: await File(path).readAsBytes(),
        folder: folder,
      );
      if (!mounted) return;
      showNotice(
        context,
        'İmzalandı ve kaydedildi',
        detail: saved.shown,
        kind: NoticeKind.success,
      );
    } catch (e) {
      if (!mounted) return;
      showNotice(
        context,
        'İmzalı belge klasöre kaydedilemedi',
        detail: '$e'.replaceFirst('Bad state: ', ''),
        kind: NoticeKind.error,
      );
    }
  }

  /// Where each document's preview was double-clicked, for its editor to
  /// open at. Set only on the way into the editor, cleared on any other.
  final _revealAt = <String, TextAnchor>{};

  /// A double-click on the page of a text document opens it for editing
  /// there. Not for a PDF, whose editing is a conversion of its own that is
  /// asked about first, and not on a phone, where two taps zoom.
  bool _editsOnDoubleClick(EvrakFile file) =>
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS) &&
      file.format.canEdit &&
      file.format != EvrakFormat.pdf;

  Future<void> _editAt(EvrakFile file, TextAnchor anchor) async {
    if (_isEditorMode || !mounted) return;
    if (_fullScreen) _setFullScreen(false);
    await _toggleEditor(file, at: anchor);
  }

  Future<void> _toggleEditor(EvrakFile file, {TextAnchor? at}) async {
    _stopPreviewSpeech();
    if (!_isEditorMode &&
        file.format == EvrakFormat.pdf &&
        !_openedEditors.contains(file.path)) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('PDF metnini düzenle'),
          content: const Text(
            'PDF\'nin mevcut metin katmanı doğrudan düzenleyiciye aktarılacak; '
            'normal metin PDF\'lerinde OCR çalıştırılmaz. Sayfa '
            'yerleşimi, imzalar, formlar ve ek açıklamalar birebir '
            'taşınmayabilir; kaynak PDF değiştirilmez. Sonucu yeni bir '
            'UDF, DOCX, RTF veya PDF dosyası olarak kaydedebilirsiniz.\n\n'
            'Metin katmanı olmayan PDF\'lerde (taranmış ya da yazıları '
            'yazdırılırken şekle dönüştürülmüş) sayfalar OCR ile okunur; bu '
            'sayfa başına birkaç saniye sürer ve sonucu kontrol etmek gerekir.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Metni düzenlemeye aktar'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    if (_isEditorMode) {
      final draft = _fileDraft(file);
      if (!await _leaveEditor()) return;
      final path = draft.savedPath?.call();
      if (path != null && path != file.path && File(path).existsSync()) {
        await _addFiles([path]);
        return;
      }
    }
    if (!mounted) return;
    final entering = !_isEditorMode;
    final stamp = entering ? _stampOf(file.path) : null;
    setState(() {
      _isEditorMode = !_isEditorMode;
      if (_isEditorMode) {
        _editorPanelsVisible = false;
        if (entering) {
          final kept = _openedEditors.contains(file.path);
          final stale = kept && stamp != _editorStamps[file.path];
          // Unsaved work stays in the editor kept; the stamp stays too, so
          // that once that work is let go of the editor is made anew.
          final renew = stale && !_fileDraft(file).hasChanges;
          if (renew) {
            _editorGenerations[file.path] =
                (_editorGenerations[file.path] ?? 0) + 1;
          }
          if (!kept || renew) _editorStamps[file.path] = stamp;
        }
        _openedEditors.add(file.path);
        if (at == null) {
          _revealAt.remove(file.path);
        } else {
          _revealAt[file.path] = at;
        }
      }
    });
  }

  void _showShortcuts() {
    if (mounted) unawaited(ShortcutsDialog.show(context));
  }

  Future<void> escapeBack() => _back(allowExit: false);

  Future<void> _back({bool allowExit = true}) async {
    if (_fullScreen) {
      _setFullScreen(false);
      return;
    }
    if (!_showLibrary &&
        _isEditorMode &&
        !_isNewDocument &&
        _selectedFile != null) {
      await _toggleEditor(_selectedFile!);
    } else if (!_showLibrary && _isNewDocument) {
      if (!await _leaveEditor()) return;
      final saved = _newDraft.savedPath?.call();
      if (saved != null && await File(saved).exists()) {
        if (mounted) await _addFiles([saved]);
      } else {
        await _goLibrary();
      }
    } else if (!_showLibrary) {
      await _goLibrary();
    } else if ((_phone && !_mobileArchive) ||
        ((_phone || _handheld) && _group == 'home')) {
      // The first page: from here back leaves Folio.
      if (allowExit &&
          Platform.isAndroid &&
          await _drafts.confirm(context) &&
          mounted) {
        await SystemNavigator.pop();
      }
    } else if (_group.startsWith('uyap:')) {
      // A case's page: its preview first, then back to the portfolio, not
      // out of Dava Dosyalarım.
      if (!CaseDetailPage.closePreview()) setState(() => _group = 'uyap');
    } else if ((_phone || _handheld) && _isOfficePage(_group)) {
      // A phone's office pages come from its first page: back goes there,
      // not to the archive.
      _goHome();
    } else if (_library.query.isNotEmpty) {
      _searchController.clear();
      _library.setQuery('');
    } else if (_group == 'images' && _galleryFromHome) {
      // The gallery came from the first page: back to it, not to Tüm
      // Evraklar on the way.
      await _selectGroup('all');
      if (mounted) _goHome();
    } else if (_library.sourceId != null ||
        _library.extensions.isNotEmpty ||
        _group != 'all') {
      await _selectGroup('all');
    } else if (_phone || _handheld) {
      _goHome();
    } else if (_mobileArchive) {
      setState(() => _mobileArchive = false);
    }
  }

  /// The first page. Its group is its own, so that a phone unfolded or
  /// folded there stays there.
  void _goHome() => setState(() {
    _group = 'home';
    _mobileArchive = false;
    _showLibrary = true;
  });

  /// A phone or a tablet, however wide it is held.
  static bool get _handheld =>
      Platform.isAndroid || Platform.isIOS || HomePage.handheldForTest;

  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _resultsFocus = FocusNode(debugLabel: 'Belge listesi');
  final _libraryResultsFocus = FocusNode(debugLabel: 'Arşiv listesi');
  late final LibraryController _library;
  int _selectedIndex = -1;
  bool _isEditorMode = false;
  bool _editorPanelsVisible = false;
  bool _showLibrary = true;

  /// Whether the panel is wide on the UYAP pages, where it is folded first.
  /// The panel opened or folded by hand, by page, for this session: it
  /// stays so on that page until the lawyer changes it again.
  final _panelPinned = <String, bool>{};

  /// The folded panel looked into: open over the page while the pointer is
  /// on it.
  bool _panelPeek = false;
  Timer? _peekSoon;

  /// The page the panel's choice is kept for: every case page is one.
  String get _panelPage => _isUyapGroup(_group) ? 'uyap' : _group;

  /// Whether the panel shows only its icons: by the lawyer's choice, else
  /// by the window and the page. A narrow window, the editor and the pages
  /// that want room (the cases, the clients, a wide book) fold it; one the
  /// lawyer opened or folded here stays so.
  bool _panelFolded(bool compact, double width) {
    if (compact || !_showLibrary) return true;
    switch (widget.appearance.panelMode) {
      case PanelMode.open:
        return false;
      case PanelMode.folded:
        return true;
      case PanelMode.auto:
        final pinned = _panelPinned[_panelPage];
        if (pinned != null) return !pinned;
        return _foldsPanel ||
            (_group == 'kasa' && width < 1400) ||
            // A conversation wants the room: the menu folds to its icons.
            _group == 'yapayzeka' ||
            width < 1200;
    }
  }

  /// The panel, drawn over its room: folded to its icons, it opens over the
  /// page while the pointer rests on it, and folds again when it leaves.
  Widget _panel(bool folded) {
    final peeking = folded && _panelPeek;
    return MouseRegion(
      onEnter: (_) {
        if (!folded) return;
        _peekSoon?.cancel();
        _peekSoon = Timer(const Duration(milliseconds: 280), () {
          if (mounted) setState(() => _panelPeek = true);
        });
      },
      onExit: (_) {
        _peekSoon?.cancel();
        if (_panelPeek && !_panelTapped) setState(() => _panelPeek = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          boxShadow: peeking
              ? const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 24,
                    offset: Offset(4, 0),
                  ),
                ]
              : const [],
        ),
        child: _sidebar(
          folded && !peeking,
          open: !folded || (peeking && _panelFixed),
        ),
      ),
    );
  }

  /// Whether the panel is folded whatever the lawyer chose: a window
  /// narrower than the panel and the page side by side (a tablet, an
  /// unfolded Fold) or the editor. There, its button opens it over the page.
  bool _panelFixed = false;

  /// The panel opened over the page by its button, not by the pointer
  /// resting on it: a tap beside it, or a choice in it, folds it again.
  bool _panelTapped = false;

  /// The panel opened or folded by hand on this page.
  void _togglePanel(bool open) => setState(() {
    if (_panelFixed) {
      _panelPeek = _panelTapped = !_panelPeek;
      return;
    }
    _panelPinned[_panelPage] = !open;
    _panelPeek = _panelTapped = false;
  });

  /// The panel opened over the page folded again.
  void _foldPeek() {
    if (_panelPeek) {
      setState(() => _panelPeek = _panelTapped = false);
    }
  }

  bool _previewExpanded = false;

  /// Text providers owned by the open PDFium viewers. This is the same text
  /// selection/copy exposes, not the flattened archive index or OCR output.
  final _pdfTextLoaders = <String, PdfTextLoader>{};

  Future<String?> _loadViewerPdfText(String path) async {
    // The viewer and editor are switched in the same frame. Give PDFium a
    // short chance to publish its loader before falling back to the worker
    // extractor; no parsing or polling runs on the UI isolate.
    for (var attempt = 0; attempt < 30; attempt++) {
      final loader = _pdfTextLoaders[path];
      if (loader != null) return loader();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  void _windowFullScreen() {
    if (mounted) setState(() {});
  }

  /// Reading a document with nothing else on screen. On a phone the header and
  /// the action row take a sixth of the display before the document starts,
  /// and a viewer that cannot get out of the way is not a viewer.
  bool _fullScreen = false;

  void _setFullScreen(bool value) {
    if (_fullScreen == value) return;
    setState(() => _fullScreen = value);
    SystemChrome.setEnabledSystemUIMode(
      value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  final bool _includeSubfolders = true;
  bool _newEditorOpened = false;
  bool _isNewDocument = false;

  /// Folio opens on its first page, laid out for a phone or for a wide
  /// window; tests start in the archive.
  String _group =
      Platform.environment.containsKey('FLUTTER_TEST') &&
          !HomePage.handheldForTest
      ? 'all'
      : 'home';

  /// The UYAP cases kept on this computer, listed under UYAP in the sidebar.
  List<(UyapCaseRecord, int)> _uyapCases = const [];
  int _uyapTotal = -1;

  /// The portfolio's open cases (Dava Dosyalarım's own count); null until
  /// it is read. The cases above are only those kept in detail.
  int? _portfolioOpen;

  /// Looks again when a case changed in this window, or the archive grew:
  /// documents saved from an editor window of its own come in that way.
  /// A refresh writes a case's record several times; the records, all
  /// read from disk, are read once it is quiet, not each time, which held
  /// the window while a case's page refreshed.
  void _reloadUyapCases() {
    // Tests do not list the lawyer's real cases; one with a store of its
    // own does.
    if (Platform.environment.containsKey('FLUTTER_TEST') &&
        UyapCaseStore.isReal) {
      return;
    }
    _uyapReloadSoon?.cancel();
    _uyapReloadSoon = Timer(const Duration(seconds: 2), () {
      _uyapReloadSoon = null;
      if (mounted) _readUyapCases();
    });
  }

  Timer? _uyapReloadSoon;

  void _readUyapCases() {
    unawaited(
      UyapCaseStore.instance.cases().then((cases) {
        if (mounted) setState(() => _uyapCases = cases);
      }, onError: (Object _) {}),
    );
  }

  void _archiveChanged() {
    if (_library.total == _uyapTotal) return;
    _uyapTotal = _library.total;
    _reloadUyapCases();
  }

  EvrakFile? get _selectedFile =>
      _selectedIndex >= 0 && _selectedIndex < _files.length
      ? _files[_selectedIndex]
      : null;

  @override
  void initState() {
    super.initState();
    AiSettings.on.addListener(_aiSwitched);
    AiAssistant.phoneKey.addListener(_aiSwitched);
    AiAtolye.linked.addListener(_aiSwitched);
    // A phone reads the switch too: the cases' AI tab follows it.
    if (!AppEdition.isOfis) {
      unawaited(AiSettings.load());
      unawaited(AiAssistant.lookForPhoneKey());
      // Atölye's programs, on a phone that has it.
      unawaited(AiAtolye.look());
    }
    UpdateCheck.instance.available.addListener(_updateAvailable);
    UpdateCheck.instance.start();
    _recentDocuments.load().then((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkRecovery();
    });
    DocumentHistory.recoveryChanges.addListener(_checkRecovery);
    PortalSync.setupOffer.addListener(_offerSetup);
    PortalSync.newCaseNotice.addListener(_newCaseTold);
    _library = widget.library ?? LibraryController();
    _library.addListener(_changed);
    _library.addListener(_archiveChanged);
    UyapCaseStore.changes.addListener(_reloadUyapCases);
    _library.initialize();
    // UYAP documents saved from an editor window of its own, which keeps no
    // archive, are searched from the next start.
    // A profile already read names the lawyer at once.
    _lawyerName = LawyerProfile.held?.lawyer?.titled ?? '';
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(searchUyapFolder(_library).catchError((Object _) => false));
      unawaited(_countAgenda());
      unawaited(_fillFromLifeos());
      // The office's network, if this Folio had joined it.
      unawaited(OfficeNetwork.instance.resume());
      OfficeNetwork.instance.incoming.addListener(_pairingAsked);
      OfficeNetwork.instance.incomingOffer.addListener(_offerCame);
      OfficeNetwork.instance.arrived.addListener(_filesArrived);
      // Documents shared live with this device from the person's others.
      LiveShare.instance.listen(OfficeNetwork.instance);
      LiveShare.instance.incoming.addListener(_liveCame);
      // An invitation's link that opened Folio, or comes while it runs.
      LiveLinks.came.addListener(_linkCame);
      WidgetsBinding.instance.addPostFrameCallback((_) => _linkCame());
      OfficeNetwork.instance.liveInvite.addListener(_guestInvited);
      tellOffice(OfficeNetwork.instance);
      // The agenda's alarms: deadlines' last days, hearings (B23).
      AgendaReminders.start(private: () => AppLock.instance.locked);
      // LifeOS's notification centre shows the agenda from a file of its
      // own (lifeOSArch docs/folio-ajanda.md), kept current here.
      LifeosAgendaWriter.start(lawyer: () => _lawyerName);
      // Hat (telefon uygulaması): müvekkil özeti ve görüşme notları.
      HatBridgeWriter.start();
      OfficeNetwork.instance.addListener(_officeCounted);
      // Each UYAP channel syncs when it connects, the agenda open or not.
      PortalSync.instance.addListener(_portalSynced);
      PortalSync.instance.noticesVersion.addListener(_portalSynced);
      // The agenda and the sessions kept alike with the person's own
      // devices, once the portals' sessions are started.
      unawaited(
        OwnSync.instance.start().then((_) {
          // On different networks, over the relay (canli.lifeos.com.tr).
          if (OwnSync.instance.isOn(OwnSync.remote)) {
            OwnRemote.instance.start();
          }
        }),
      );
      FolderSync.instance.onAdded = (path) =>
          unawaited(_library.addPaths([path]));
      unawaited(FolderSync.instance.start());
      OfficeInbox.instance.addListener(_inboxChanged);
      // Whose Folio it is, for a forgotten lock password and e-Devlet.
      UyapMobileApi.instance.session.addListener(_bindWhose);
      _bindWhose();
      unawaited(OfficeInbox.instance.start());
      // New UYAP notifications, told on the computer's or phone's own.
      PortalSync.instance.onNewNotices = (n) => unawaited(
        PortalDatabase.shared().then((db) => tellUyapNotices(db, n)),
      );
      // And documents new to the cases, found by a sync or brought by
      // another own device.
      _caseNews.start();
      SystemNotices.instance.onOpen = (p) => unawaited(_openToldNotice(p));
      // Leave for them is asked when the first one comes, not at start;
      // a word clicked while Folio was closed opens what it told of.
      unawaited(
        SystemNotices.instance.prepare().then((_) async {
          // Android 13 and later show none without leave: asked at start
          // while the lawyer wants them, not when the first one is lost.
          if (Platform.isAndroid || Platform.isIOS) {
            final db = await PortalDatabase.shared();
            if (UyapNoticeAlerts.of(db).on) {
              await SystemNotices.instance.askLeave();
            }
          }
        }),
      );
      unawaited(
        PortalDatabase.shared().then((db) {
          BackgroundNotices.seen(db);
          return BackgroundNotices.schedule(UyapNoticeAlerts.of(db));
        }),
      );
    }
    _incoming = _intents.paths.listen(
      (paths) {
        if (mounted) _addFiles(paths, index: false, external: true);
      },
      onError: (Object error) {
        if (mounted) {
          showNotice(context, error.toString(), kind: NoticeKind.error);
        }
      },
    );
    _intents.start();
    _desktopIncoming = widget.desktopLaunches?.listen((paths) {
      if (mounted) {
        final launch = DocumentLaunch.parse(paths);
        _addFiles(
          launch.paths,
          index: false,
          external: true,
          edit: launch.edit,
        );
      }
    });
    // Out of sight and back again on a phone (didChangeAppLifecycleState):
    // an iPhone's too, not only Android's.
    if (Platform.isAndroid || Platform.isIOS) {
      WidgetsBinding.instance.addObserver(this);
    }
    if (Platform.isAndroid) {
      windowFullScreen.addListener(_windowFullScreen);
      _startMobileWatch();
      _folderChanges = _intents.changes.listen((_) {
        _folderDebounce?.cancel();
        _folderDebounce = Timer(
          const Duration(milliseconds: 750),
          () => _library.refresh(),
        );
      });
    }
    if (widget.initialAgenda case final agenda?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(openAgenda(agenda.uid));
      });
    }
    if (widget.initialPaths.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _addFiles(
            widget.initialPaths,
            index: false,
            external: true,
            edit: widget.initialEdit,
          );
        }
      });
    }
  }

  void _startMobileWatch() {
    _mobileRefresh?.cancel();
    _mobileRefresh = Timer.periodic(
      // ContentObserver normally reports changes immediately and resuming the
      // app also reconciles once. This is only a fallback for providers that
      // do not emit notifications; walking and comparing a large SAF tree
      // every 30 seconds kept storage and CPU busy on an otherwise idle phone.
      const Duration(minutes: 5),
      (_) {
        if (_library.sources.any((source) => source.folder)) {
          _library.refresh();
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isAndroid || Platform.isIOS) {
      final away = state != AppLifecycleState.resumed;
      PortalSync.started?.paused = away;
      if (!away) {
        unawaited(PortalDatabase.shared().then(BackgroundNotices.seen));
        // Back in sight: what the background check brought is shown, and
        // it is looked again.
        unawaited(_countAgenda());
        unawaited(PortalSync.started?.syncNotices(auto: true));
        // The office's files waiting for another device go now.
        unawaited(OfficeNetwork.instance.retryPending());
        // Hat's notes kept, what it may see written again.
        unawaited(HatBridgeWriter.refresh());
        // Atölye, installed or removed meanwhile.
        unawaited(AiAtolye.look());
      }
    }
    if (!Platform.isAndroid) return;
    if (state == AppLifecycleState.resumed) {
      _library.refresh();
      _startMobileWatch();
    } else {
      _mobileRefresh?.cancel();
    }
  }

  void _changed() {
    if (_searchController.text != _library.query) {
      _searchController.text = _library.query;
    }
    if (mounted) setState(() {});
  }

  int _officeUnread = 0, _officeTasks = 0;

  /// Whether an office is founded: Görevler and Mesajlar are shown only
  /// then.
  bool _officeFounded = false;

  /// The office's counts for the menus, redrawn only when they change: the
  /// network speaks often, a transfer's progress at every piece.
  void _officeCounted() {
    final net = OfficeNetwork.instance;
    final me = net.me;
    final unread = net.chats.unreadAll(me);
    final open = net.tasks.all
        .where((t) => t.open && t.assignees.containsKey(me))
        .length;
    final office = net.ledger.officeId != null;
    if (mounted &&
        (unread != _officeUnread ||
            open != _officeTasks ||
            office != _officeFounded)) {
      setState(() {
        _officeUnread = unread;
        _officeTasks = open;
        _officeFounded = office;
      });
    }
  }

  /// Gelenler's folder into the archive's search, or out of it.
  Future<void> _inboxSearchable(bool on) async {
    try {
      final inbox = (await OfficeNetwork.instance.inbox()).path;
      final kept = _library.sources.where((s) => p.equals(s.path, inbox));
      if (on && kept.isEmpty) await _library.addPaths([inbox]);
      if (!on) {
        for (final s in kept.toList()) {
          await _library.removeSource(s.id);
        }
      }
    } catch (_) {}
  }

  /// Whose Folio it is, from the profile or UYAP Mobil's session: for a
  /// forgotten lock password to be renewed by e-Devlet.
  void _bindWhose() => unawaited(() async {
    var tc = await profileTc();
    if (tc.isEmpty) tc = UyapMobileApi.instance.session.value?.tckn ?? '';
    if (tc.isNotEmpty) await AppLock.instance.bindIdentity(tc);
  }());

  void _inboxChanged() {
    if (mounted) setState(() {});
  }

  /// Files came on their own: the inbox is searched in the archive, and
  /// the user is told where, with the first a tap away.
  Future<void> _filesArrived() async {
    final net = OfficeNetwork.instance;
    final t = net.arrived.value;
    if (t == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Searched in the archive only when the user said so in Gelenler:
    // what comes may be confidential.
    if (OfficeInbox.instance.searchable) {
      await _inboxSearchable(true);
    }
    if (!mounted) return;
    final from = t.peer.device.isNotEmpty ? t.peer.device : t.peer.name;
    final first = t.saved.first;
    messenger?.showSnackBar(
      SnackBar(
        key: const ValueKey('files-arrived'),
        duration: const Duration(seconds: 8),
        content: Text(
          '${t.saved.length == 1 ? p.basename(first) : '${t.saved.length} dosya'}'
          ' geldi · Gönderen: $from'
          '${t.note.isNotEmpty ? ' · “${t.note}”' : ''}. Gelenler’de.',
        ),
        action: FileLibrary.supports(first)
            ? SnackBarAction(
                label: 'Aç',
                onPressed: () =>
                    unawaited(_openRecent(EvrakFile.fromPath(first))),
              )
            : null,
      ),
    );
  }

  /// A known device offers files: asked wherever the user is.
  void _offerCame() {
    final net = OfficeNetwork.instance;
    final t = net.incomingOffer.value;
    if (t == null || !mounted) return;
    net.incomingOffer.value = null;
    if (t.finished) return;
    unawaited(OfficeOfferDialog.show(context, t, () => net.acceptOffer(t)));
  }

  /// Another Folio asked to know this one: its code shown wherever the
  /// user is.
  /// The live documents already told of.
  final _liveTold = <LiveSession>{};

  /// A document shared live from another of the person's devices or a
  /// colleague's: asked, and opened at once if joined.
  void _liveCame() {
    for (final session in LiveShare.instance.incoming.value) {
      // A guest's is opened by its own invitation's answer.
      if (session.asGuest || !_liveTold.add(session) || !mounted) continue;
      unawaited(() async {
        final joined = await LiveInviteDialog.show(context, session);
        if (joined && mounted && !session.ended) {
          await LiveDocumentPage.open(context, session);
        }
      }());
    }
    _liveTold.removeWhere((s) => s.ended);
  }

  /// A document shared live from another office, joined by the code its
  /// sharer sent (live_remote.dart): at once when [start], the person
  /// having said Katıl already; else [code] shown to join with.
  Future<void> _joinRemote({String? code, bool start = false}) async {
    final session = await RemoteJoinDialog.show(
      context,
      code: code,
      start: start,
    );
    if (session != null && mounted && !session.ended) {
      await LiveDocumentPage.open(context, session);
    }
  }

  /// The last invitation link taken (LiveLinks.came), not taken twice.
  int _linkTaken = 0;

  /// An invitation's link opened Folio: asked to join, its code in place.
  void _linkCame() {
    final came = LiveLinks.came.value;
    if (came == null || came.n == _linkTaken || !mounted) return;
    _linkTaken = came.n;
    unawaited(_joinRemote(code: came.code));
  }

  /// Canlı belge (approved mockup, 26 Ekim 2026): a code to join with, or
  /// a document to share, without going into the editor first.
  Future<void> _liveHub({bool join = true}) => LiveHub.show(
    context,
    recent: _recentDocuments.files,
    join: join,
    onJoin: (code) => unawaited(_joinRemote(code: code, start: true)),
    onShare: (file) => unawaited(_shareLive(file)),
    onPick: () => unawaited(_pickToShareLive()),
  );

  /// How many times each document was asked to be shared live as it
  /// opens: its editor shares it once for each (EditorWidget.liveAsk).
  final _liveAsk = <String, int>{};

  /// [file] opened in the editor here and shared live with another
  /// office, its code made at once.
  Future<void> _shareLive(EvrakFile file) async {
    if (!LiveHub.shareable(file.format)) return;
    setState(() => _liveAsk[file.path] = (_liveAsk[file.path] ?? 0) + 1);
    await _openRecent(file, edit: true);
  }

  Future<void> _pickToShareLive() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Canlı paylaşılacak belge',
      type: FileType.custom,
      allowedExtensions: [
        for (final f in EvrakFormat.values)
          if (LiveHub.shareable(f)) f.defaultExtension,
      ],
    );
    final path = result?.files.single.path;
    if (!mounted || path == null) return;
    await _shareLive(EvrakFile.fromPath(path));
  }

  /// A Folio of no office's inviting this one to its live document.
  void _guestInvited() {
    final invite = OfficeNetwork.instance.liveInvite.value;
    if (invite == null || !mounted || identical(invite, _guestTold)) return;
    _guestTold = invite;
    unawaited(() async {
      final session = await LiveGuestInviteDialog.show(context, invite);
      if (session != null && mounted && !session.ended) {
        await LiveDocumentPage.open(context, session);
      }
    }());
  }

  GuestInvite? _guestTold;

  void _pairingAsked() {
    final incoming = OfficeNetwork.instance.incoming;
    final pairing = incoming.value;
    if (pairing == null || !mounted) return;
    incoming.value = null;
    if (pairing.finished) return;
    unawaited(OfficePairingDialog.show(context, pairing));
  }

  /// A portal connected and the portfolio never read: the setup offered,
  /// for the lawyer to start (docs/uyap-hedef-harita.md §6).
  void _offerSetup() {
    if (!PortalSync.setupOffer.value || !mounted) return;
    unawaited(UyapSetupDialog.show(context));
  }

  /// UYAP told of a case not in the portfolio, with Folio not reading
  /// UYAP of itself: the lawyer reads the portfolio again when they will.
  void _newCaseTold() {
    if (PortalSync.newCaseNotice.value == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 12),
        content: const Text(
          'UYAP yeni bir dosyada vekil kaydınızı bildirdi; dosya portföyde '
          'yok.',
        ),
        action: SnackBarAction(
          label: 'Portföyü yenile',
          onPressed: () {
            PortalSync.begin();
            unawaited(
              PortalSync.instance.syncPortfolio(full: true, newCase: true),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    AiSettings.on.removeListener(_aiSwitched);
    AiAssistant.phoneKey.removeListener(_aiSwitched);
    AiAtolye.linked.removeListener(_aiSwitched);
    PortalSync.newCaseNotice.removeListener(_newCaseTold);
    PortalSync.setupOffer.removeListener(_offerSetup);
    _keptSearch?.dispose();
    _caseNews.dispose();
    OfficeNetwork.instance.incoming.removeListener(_pairingAsked);
    LiveShare.instance.incoming.removeListener(_liveCame);
    LiveLinks.came.removeListener(_linkCame);
    OfficeNetwork.instance.liveInvite.removeListener(_guestInvited);
    OfficeNetwork.instance.removeListener(_officeCounted);
    OfficeNetwork.instance.incomingOffer.removeListener(_offerCame);
    OfficeNetwork.instance.arrived.removeListener(_filesArrived);
    OfficeInbox.instance.removeListener(_inboxChanged);
    UyapMobileApi.instance.session.removeListener(_bindWhose);
    _stopPreviewSpeech();
    UpdateCheck.instance.available.removeListener(_updateAvailable);
    DocumentHistory.recoveryChanges.removeListener(_checkRecovery);
    WidgetsBinding.instance.removeObserver(this);
    windowFullScreen.removeListener(_windowFullScreen);
    _mobileRefresh?.cancel();
    _folderDebounce?.cancel();
    _folderChanges?.cancel();
    _incoming?.cancel();
    _desktopIncoming?.cancel();
    _intents.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _resultsFocus.dispose();
    _libraryResultsFocus.dispose();
    _library.removeListener(_changed);
    PortalSync.instance.removeListener(_portalSynced);
    PortalSync.started?.noticesVersion.removeListener(_portalSynced);
    _countSoon?.cancel();
    _library.removeListener(_archiveChanged);
    UyapCaseStore.changes.removeListener(_reloadUyapCases);
    _uyapReloadSoon?.cancel();
    if (widget.library == null) _library.dispose();
    super.dispose();
  }

  /// [edit]: chosen from the home's Editör, straight into this window's
  /// editor.
  Future<void> _pickFiles({bool edit = false}) async {
    final result = await FilePicker.pickFiles(
      allowMultiple: !edit,
      type: FileType.custom,
      allowedExtensions: EvrakFormat.supportedExtensions,
    );
    if (mounted && result != null) {
      _addFiles(result.paths.whereType<String>().toList(), edit: edit);
    }
  }

  /// The settings (docs/design/ayarlar-taslak.png): a page of their own,
  /// over everything on a phone, in the window's place on a computer.
  void _openSettings() {
    if (MediaQuery.sizeOf(context).width < 700) {
      unawaited(
        SettingsPage.open(
          context,
          library: _library,
          appearance: widget.appearance,
        ).then((_) => _loadLawyerName()),
      );
      return;
    }
    _settingsFrom = _group == 'ayarlar' ? _settingsFrom : _group;
    unawaited(_selectGroup('ayarlar'));
  }

  /// A folder added to the archive, chosen as the phone or the computer
  /// chooses folders; its documents are indexed as they are found.
  Future<void> _addFolder() async {
    try {
      final path = DocumentIntents.picksFolders
          ? await pickPhoneFolder(context)
          : await FilePicker.getDirectoryPath(
              dialogTitle: 'Arşive eklenecek klasörü seçin',
            );
      if (path != null && mounted) {
        await _library.addPaths([path], recursive: true);
      }
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Klasör eklenemedi',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
    }
  }

  /// Where the settings were opened from, to go back to.
  String _settingsFrom = 'all';

  Widget _settingsPage() => SettingsPage(
    library: _library,
    appearance: widget.appearance,
    onBack: () {
      unawaited(_selectGroup(_settingsFrom));
      unawaited(_loadLawyerName());
    },
  );

  Future<void> _addFiles(
    List<String> paths, {
    bool index = true,
    bool external = false,
    bool edit = false,
  }) async {
    if (paths.isEmpty || !await _leaveEditor()) return;
    final folders = paths
        .where((path) => Directory(path).existsSync())
        .toList();
    final files = paths
        .where((path) => !folders.contains(path) && FileLibrary.supports(path))
        .toList();
    EvrakFile? pdfToEdit;
    if (files.isNotEmpty) {
      _searchFocus.unfocus();
      setState(() {
        for (final path in files) {
          if (!_files.any((f) => f.path == path)) {
            _files.add(EvrakFile.fromPath(path));
          }
        }
        _selectedIndex = _files.indexWhere((f) => f.path == files.first);
        if (external) _previewExpanded = true;
        final requestedEdit = edit && _selectedFile!.format.canEdit;
        // PDF import needs the same explicit fidelity warning whether it was
        // requested inside Folio or through the OS "Folio ile düzenle" verb.
        // Other formats can still open directly into their native editor.
        pdfToEdit = requestedEdit && _selectedFile!.format == EvrakFormat.pdf
            ? _selectedFile
            : null;
        _isEditorMode = requestedEdit && pdfToEdit == null;
        if (_isEditorMode) {
          final path = _selectedFile!.path;
          if (!_openedEditors.contains(path)) {
            _editorStamps[path] = _stampOf(path);
          }
          _openedEditors.add(path);
          _editorPanelsVisible = false;
        }
        _isNewDocument = false;
        _showLibrary = false;
      });
    } else if (folders.isNotEmpty) {
      setState(() => _showLibrary = true);
    }
    if (files.isNotEmpty) unawaited(_rememberFiles(files));
    if (pdfToEdit != null && mounted) await _toggleEditor(pdfToEdit!);
    if (index && !(Platform.isAndroid && folders.isEmpty)) {
      _library.addPaths([...folders, ...files], recursive: _includeSubfolders);
    }
  }

  /// Moves to the document beside this one, for a swipe that ran off the end
  /// of the one on screen. The order is the order on the shelf, so a folder of
  /// photographs reads like one.
  Future<void> _stepFile(bool forward) async {
    if (_isEditorMode) return;
    _stopPreviewSpeech();
    final current = _selectedFile?.path;
    if (current == null) return;

    // The list on screen is what a swipe walks. Opening one photograph out of
    // a folder of six hundred and then being able to reach only the ones
    // already opened is not a gallery.
    final hits = _library.hits;
    final at = hits.indexWhere((hit) => hit.file.path == current);
    if (at >= 0) {
      final next = at + (forward ? 1 : -1);
      if (next < 0) return;
      if (next >= hits.length) {
        // The end of what has been loaded is not the end of the folder.
        if (_library.hits.length >= _library.matches) return;
        await _library.searchNow(more: true);
        if (!mounted || _library.hits.length <= next) return;
        await _selectFile(_library.hits[next].file);
        return;
      }
      await _selectFile(hits[next].file);
      return;
    }

    // Opened from somewhere else — the desktop, a share — so walk those.
    if (_files.length < 2 || _selectedIndex < 0) return;
    final next = _selectedIndex + (forward ? 1 : -1);
    if (next < 0 || next >= _files.length) return;
    await _selectFile(_files[next]);
  }

  Future<void> _selectFile(EvrakFile file) async {
    if (!await _leaveEditor()) return;
    if (file.path != _selectedFile?.path) _stopPreviewSpeech();
    _searchFocus.unfocus();
    _library.rememberQuery();
    setState(() {
      var index = _files.indexWhere((f) => f.path == file.path);
      if (index < 0) {
        _files.add(file);
        index = _files.length - 1;
      }
      _selectedIndex = index;
      _showLibrary = false;
      _isEditorMode = false;
      _isNewDocument = false;
    });
    // Unconditionally: asking whether the list held the keyboard first does
    // not work, because requestFocus does not take effect while the frame
    // that called it is still running, so the answer was always no. It is
    // safe to always offer, since the offer is declined if anything else
    // has the keyboard — a photograph opened from the gallery takes it for
    // itself, and that request comes after this one.
    _returnFocusToList();
  }

  /// Hands the keyboard back to the list beside the preview.
  ///
  /// It is a different list from the one that was just clicked — the wide
  /// archive gives way to a narrow column — and on the frame after the
  /// choice that column is not in the tree yet. The single attempt this
  /// replaces found no context, gave up quietly, and left the keyboard with
  /// nobody: arrow keys did nothing at all until the reader clicked the
  /// page. Tried again over the next few frames instead, and abandoned if
  /// something else has taken the keyboard in the meantime, which is not
  /// ours to take back.
  void _returnFocusToList([int left = 5]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _showLibrary) return;
      final holder = FocusManager.instance.primaryFocus;
      // The wide archive list counts as nobody here: it is our own node and
      // it is on its way out of the tree, which is precisely how the
      // keyboard ended up with nobody. Anything else that has taken it is
      // left alone.
      final ours = holder == _libraryResultsFocus || holder == _resultsFocus;
      if (holder != null && holder is! FocusScopeNode && !ours) return;
      if (_resultsFocus.context != null) {
        _resultsFocus.requestFocus();
        return;
      }
      if (left > 0) _returnFocusToList(left - 1);
    });
  }

  /// The gallery opened from the phone's first page, which a tablet's narrow
  /// room has too: back goes there.
  bool _galleryFromHome = false;

  Future<void> _selectGroup(String value, {bool asked = false}) async {
    if (!await _leaveEditor()) return;
    _galleryFromHome = false;
    ScrollChrome.show();
    setState(() {
      if (!asked) _forgetAsked();
      _group = value;
      _mobileArchive = true;
      _showLibrary = true;
    });
    // Case law and the UYAP cases are not ways of looking at the archive
    // but places of their own, so the archive's filters are left as they
    // were: coming back finds the documents where they were left.
    if (value == 'caselaw' ||
        value == 'home' ||
        value == 'agenda' ||
        value == 'uets' ||
        value == 'bildirim' ||
        value == 'buro' ||
        value == 'senkron' ||
        value == 'gelenler' ||
        value == 'gorevler' ||
        value == 'muvekkiller' ||
        value == 'kasa' ||
        value == 'yapayzeka' ||
        value == 'mesajlar' ||
        value == 'ayarlar' ||
        _isUyapGroup(value)) {
      return;
    }
    final types = value == 'all'
        ? <String>[]
        : EvrakFormat.supportedExtensions
              .where(
                (ext) =>
                    EvrakFormat.fromExtension(ext).isVisual ==
                    (value == 'images'),
              )
              .toList();
    _library.filter(types: types, clearFolder: true);
  }

  /// The office's own pages, which bring their headings and fill the page.
  static bool _isFullPage(String group) =>
      group == 'home' ||
      group == 'agenda' ||
      group == 'uets' ||
      group == 'bildirim' ||
      group == 'buro' ||
      group == 'senkron' ||
      group == 'gelenler' ||
      group == 'gorevler' ||
      group == 'muvekkiller' ||
      group == 'kasa' ||
      group == 'yapayzeka' ||
      group == 'mesajlar' ||
      group == 'ayarlar';

  /// The office's pages a phone opens from its first page.
  static bool _isOfficePage(String group) =>
      _isUyapGroup(group) ||
      group == 'agenda' ||
      group == 'uets' ||
      group == 'bildirim' ||
      group == 'buro' ||
      group == 'senkron' ||
      group == 'gelenler' ||
      group == 'gorevler' ||
      group == 'muvekkiller' ||
      group == 'kasa' ||
      group == 'yapayzeka' ||
      group == 'mesajlar' ||
      group == 'ayarlar';

  /// Laid out as a phone, as the window's build decides.
  bool get _phone {
    final size = MediaQuery.sizeOf(context);
    return size.width < 700 || (size.height < 500 && size.width < 1000);
  }

  /// The pages the sidebar folds on, for their room: UYAP's (as the
  /// lawyer chose) and the clients'; widened again by its button.
  bool get _foldsPanel =>
      _group == 'muvekkiller' ||
      (_isUyapGroup(_group) && widget.appearance.foldPanelOnUyap);

  static bool _isUyapGroup(String group) =>
      group == 'uyap' || group.startsWith('uyap:');

  /// The hearings today, for the badge beside Ajanda in the sidebar.
  /// Where the headings were last folded; see [ScrollChrome].
  String? _chromePlace;

  int _agendaToday = 0;

  /// The UETS notices not yet read, for the badge beside Tebligatlarım.
  int _uetsUnread = 0;

  /// UYAP's notifications not yet read, for the badge beside them.
  int _uyapNoticesUnread = 0;

  /// The deadlines that end today, for the phone's first page.
  int _deadlinesToday = 0;

  /// The cases with news in them, for the badge beside Dava Dosyalarım.
  int _uyapFresh = 0;

  /// The office as the first page shows it.
  DesktopHomeOffice _office = const DesktopHomeOffice(loaded: false);

  /// "Av. Deniz Yılmaz": the profile's lawyer, else the UYAP Mobil user.
  String _lawyerName = '';

  /// The AI panel beside the preview (AiPanel).
  bool _aiOpen = false;

  /// The Yapay zekâ page as last asked for from a case's page.
  String? _aiChat;
  UyapCaseRecord? _aiCase;
  int _aiVersion = 0;

  /// The AI features turned on or off in the settings: off, their button
  /// and panel go.
  void _aiSwitched() {
    // What the phone asks is answered here while the features are on.
    if (AiAssistant.shown) {
      AiRelay.instance.start();
      // The programs on this computer, while the lawyer lets them.
      if (Platform.isLinux) ExternalHost.instance.start();
      // Folio Ajan, its own program, asks through its folder.
      if (Platform.isLinux) AjanBridge.host.start();
    } else {
      AiRelay.instance.stop();
      ExternalHost.instance.stop();
      AjanBridge.host.stop();
    }
    if (!mounted) return;
    setState(() {
      if (!AiSettings.on.value) _aiOpen = false;
    });
  }

  /// Told by the portals' syncs, often while one runs: counted again once
  /// they have been quiet a moment, not each time, which froze the window.
  void _portalSynced() {
    _countSoon?.cancel();
    _countSoon = Timer(const Duration(milliseconds: 800), () {
      _countSoon = null;
      if (!mounted) return;
      unawaited(_countAgenda());
      if (_lawyerName.isEmpty) unawaited(_loadLawyerName());
    });
  }

  Timer? _countSoon;

  /// On Linux, a profile with no lawyer takes what LifeOS's installer
  /// asked, once (LifeosProfile.fillAtStart), and says so; then the name.
  Future<void> _fillFromLifeos() async {
    if (Platform.isLinux && await LifeosProfile.fillAtStart() && mounted) {
      showNotice(
        context,
        'LifeOS kurulumunda verdiğiniz bilgiler profilinize eklendi',
        detail: 'Ayarlar › Profil’den değiştirebilirsiniz.',
        kind: NoticeKind.success,
      );
    }
    await _loadLawyerName();
  }

  Future<void> _loadLawyerName() async {
    var name = '';
    try {
      name = (await LawyerProfile.load()).lawyer?.titled ?? '';
    } catch (_) {}
    if (name.isEmpty) {
      var user = UyapMobileApi.instance.session.value?.user ?? '';
      if (user == 'UYAP Mobil') user = '';
      // Logged in through the web portal alone: its name.
      if (user.isEmpty) {
        user = UyapWebService.instance.session.value?.user ?? '';
      }
      if (user.trim().isNotEmpty) name = 'Av. ${titleCaseTr(user.trim())}';
    }
    if (mounted && name != _lawyerName) {
      setState(() => _lawyerName = name);
      // Whose side a case is on, and who sent a document, go by it.
      unawaited(_countAgenda());
    }
  }

  /// Counted once at a time: asked again while counting, counted once more
  /// after, not once for each time asked.
  Future<void> _countAgenda() async {
    if (_counting) {
      _countAgain = true;
      return;
    }
    _counting = true;
    try {
      do {
        _countAgain = false;
        await _countAgendaNow();
      } while (_countAgain && mounted);
    } finally {
      _counting = false;
    }
  }

  bool _counting = false, _countAgain = false;

  Future<void> _countAgendaNow() async {
    try {
      final db = await PortalDatabase.shared();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = today.add(const Duration(days: 1));
      // Each read once: every one decodes what it reads, on this thread.
      final todays = db.hearings(from: today, to: tomorrow);
      final count = todays.length;
      final kept = db.notices();
      final cases = db.cases();
      final unread = kept.where((n) => n.unread).length;
      final open = cases.values
          .where(
            (c) =>
                c.family == CaseFamily.court &&
                !isClosedStatus(c.status?.value),
          )
          .length;
      final deadlines = db
          .agenda(from: today, to: tomorrow)
          .where((i) => i.kind == 'deadline' && !i.done)
          .length;
      final unreadNotices = [
        for (final n in db.uyapNotices())
          if (!n.read) n,
      ];
      if (mounted) {
        setState(() {
          _agendaToday = count;
          _uetsUnread = unread;
          _uyapNoticesUnread = unreadNotices.length;
          _deadlinesToday = deadlines;
          _portfolioOpen = open == 0 ? null : open;
          _uyapFresh = db
              .caseStates()
              .values
              .where((s) => s.fresh > 0 || s.isNew)
              .length;
        });
      }
      await _brief(db, unread);
    } catch (_) {
      // The badge is a convenience; the agenda shows the same when opened.
    }
  }

  /// The first page's briefing, made of what is kept here.
  Future<void> _brief(PortalDatabase db, int unread) async {
    final records = [
      for (final (r, _) in await UyapCaseStore.instance.cases(counted: false))
        r,
    ];
    if (!mounted) return;
    if (!_caughtUp) {
      _caughtUp = true;
      catchUpWithRecords(db, records);
    }
    final said = db.representations();
    final parties = db.caseParties();
    final byKey = {for (final r in records) caseKey(r.number, r.court): r};
    // Whom the lawyer acts for, asked only of the cases shown.
    String side(String key) {
      final read = byKey[key]?.parties ?? const [];
      final (ours, _) = splitParties(
        read.isNotEmpty ? read : parties[key] ?? const [],
        _lawyerName,
        said: said[key] ?? const [],
      );
      if (ours.isEmpty) return '';
      final first = ours.first;
      final others = ours.length - 1;
      return '${titleName(first.name)}'
          '${others > 0 ? ' ve $others kişi' : ''}'
          '${first.role.isEmpty ? '' : ' (${lowerTr(first.role)})'}';
    }

    final writable = {
      for (final e in db.clientEntries(lawyer: _lawyerName))
        if (e.client case final c?
            when [c.phone, c.phone2, c.email].any((v) => v.trim().isNotEmpty))
          for (final k in e.cases) k.caseKey,
    };
    final briefing = buildBriefing(
      db,
      records: records,
      now: DateTime.now(),
      lawyer: _lawyerName,
      side: side,
      writable: writable.contains,
      tasks: officeAgendaItems(OfficeNetwork.instance),
      ai: AiAssistant.shown,
    );
    if (!mounted) return;
    setState(
      () => _office = DesktopHomeOffice(briefing: briefing, unread: unread),
    );
  }

  bool _caughtUp = false;

  /// A petition for the agenda's [kase]: Dava Dosyalarım's own link when
  /// the case is kept there, else one made of its court and number.
  void _agendaPetition(PortalCase kase) {
    UyapCaseLink? link;
    for (final (record, _) in _uyapCases) {
      if (caseKey(record.number, record.court) == kase.key) link = record.link;
    }
    final court = kase.court;
    final kind = court.contains('Ceza')
        ? '0'
        : court.contains('İcra')
        ? '2'
        : court.contains('İdare') || court.contains('Vergi')
        ? '6'
        : '1';
    link ??= UyapCaseLink(
      jurisdiction: kind,
      courtType: '',
      courtId: '${kase.details?.value['birimId'] ?? ''}',
      court: court,
      number: kase.number,
    );
    unawaited(_newDocument(forCase: link));
  }

  /// The case of the agenda or of UETS, by the portal's [key], on its own
  /// page in Dava Dosyalarım: the portfolio has every case, nothing is
  /// added first.
  /// Straight to the case's page: the whole portfolio is not built first
  /// on the way to it.
  bool _openPortalCase(String key) {
    unawaited(_selectGroup('uyap:$key'));
    return true;
  }

  /// What the home page's search asked the page it opens to show: UYAP
  /// Dosyalarım searched for these words, a case at its parties or at a
  /// document, the agenda at a day and a hearing.
  String? _portfolioQuery;
  ({bool parties, String? document})? _caseAsked;
  DateTime? _agendaDay;
  String? _agendaHearing;

  void _forgetAsked() {
    _portfolioQuery = null;
    _caseAsked = null;
    _caseFromClient = null;
    _agendaDay = null;
    _agendaHearing = null;
  }

  /// The home page's search, made again when the lawyer's name changes:
  /// whose side a party is on goes by it.
  GlobalSearch get _globalSearch {
    final kept = _keptSearch;
    if (kept != null && kept.lawyer == _lawyerName) return kept;
    kept?.dispose();
    return _keptSearch = GlobalSearch(
      lawyer: _lawyerName,
      archive: (text, limit) => _library.peek(text, limit: limit),
    );
  }

  GlobalSearch? _keptSearch;

  /// The client card of a party the lawyer acts for, from its case.
  Future<void> _openClientNamed(String name) async {
    final db = await PortalDatabase.shared();
    final folded = UyapWebService.fold(name);
    final entry = db
        .clientEntries(lawyer: _lawyerName)
        .where(
          (e) =>
              UyapWebService.fold(e.name) == folded ||
              (e.client?.folded.contains(folded) ?? false),
        )
        .firstOrNull;
    if (!mounted) return;
    _clientAsked = entry?.key;
    await _selectGroup('muvekkiller');
  }

  /// The client a search found, for the clients' page to open.
  String? _clientAsked;

  /// The client whose card a case was opened from: going back from the
  /// case goes back to that card.
  String? _caseFromClient;

  /// A row the home page's search found: its one place.
  void _openFound(Found found) {
    switch (found) {
      case FoundCase(:final row):
        unawaited(_selectGroup('uyap:${row.key}'));
      case FoundParty(:final name, :final cases):
        if (cases.length == 1) {
          _caseAsked = (parties: true, document: null);
          unawaited(_selectGroup('uyap:${cases.single.key}', asked: true));
        } else {
          _showCases(name);
        }
      case FoundDocument(:final row, :final document):
        _caseAsked = (parties: false, document: document.key);
        unawaited(_selectGroup('uyap:${row.key}', asked: true));
      case FoundFile(:final hit):
        unawaited(_openRecent(hit.file));
      case FoundClient(:final key):
        _clientAsked = key;
        unawaited(_selectGroup('muvekkiller'));
      case FoundAgenda(:final day, :final hearing):
        _agendaDay = day;
        _agendaHearing = hearing?.key;
        unawaited(_selectGroup('agenda', asked: true));
    }
  }

  /// The search on a phone: a page of its own, left for the one place
  /// chosen in it.
  Future<void> _searchOnPhone() async {
    final exit = await Navigator.of(context).push<SearchExit>(
      MaterialPageRoute(
        builder: (_) => GlobalSearchPage(search: _globalSearch),
      ),
    );
    if (!mounted) return;
    switch (exit) {
      case SearchOpened(:final found):
        _openFound(found);
      case SearchShowCases(:final query):
        _showCases(query);
      case SearchShowFiles(:final query):
        await _selectGroup('all');
        if (!mounted) return;
        _searchController.text = query;
        _library.setQuery(query);
      case null:
    }
  }

  /// Dava Dosyalarım searched for [query].
  void _showCases(String query) {
    _portfolioQuery = query;
    unawaited(_selectGroup('uyap', asked: true));
  }

  /// What the briefing's buttons do.
  late final _briefing = BriefingHandlers(
    onAction: (item, action) => unawaited(_briefingAction(item, action)),
    onLine: (item, line) {
      final key = line.caseKey;
      if (key == null) return;
      if (line.document == null) {
        _openPortalCase(key);
      } else {
        _openCaseDocument(key, line.document!);
      }
    },
    onRead: (items) => unawaited(_briefingRead(items)),
    onDone: (item) => unawaited(_briefingDone(item)),
  );

  void _openCaseDocument(String key, String document) {
    _caseAsked = (parties: false, document: document);
    unawaited(_selectGroup('uyap:$key', asked: true));
  }

  Future<void> _briefingAction(BriefingItem item, BriefingAction action) async {
    final key = item.caseKey;
    switch (action.what) {
      case BriefingDo.openCase:
        if (key != null) _openPortalCase(key);
      case BriefingDo.openDocument:
        if (key != null) _openCaseDocument(key, action.target!);
      case BriefingDo.askAi:
        final record = [
          for (final (r, _) in await UyapCaseStore.instance.cases(
            counted: false,
          ))
            if (caseKey(r.number, r.court) == key) r,
        ].firstOrNull;
        if (mounted && record != null) _openAi(kase: record);
      case BriefingDo.openHearing:
      case BriefingDo.openDay:
        _agendaDay = DateTime.tryParse(action.target ?? '') ?? item.day;
        _agendaHearing = item.hearing;
        await _selectGroup('agenda', asked: true);
      case BriefingDo.openNotice:
        _uetsFocus = action.target;
        await _selectGroup('uets');
      case BriefingDo.openUyapNotices:
        _noticeFocus = action.target;
        await _selectGroup('bildirim');
      case BriefingDo.openTasks:
        await _selectGroup('gorevler');
      case BriefingDo.messageClient:
        if (key != null) await _messageClientOf(key, item.hearing);
      case BriefingDo.confirmDeadline:
        final db = await PortalDatabase.shared();
        final kept = db.confirmDeadline(action.target!);
        await _countAgenda();
        if (!mounted) return;
        showNotice(
          context,
          kept ? 'Süre ajandanıza eklendi' : 'Bu süre buradan onaylanamıyor',
          detail: kept ? null : 'Tebligatı açıp tebliğ gününü kontrol edin.',
          kind: kept ? NoticeKind.success : NoticeKind.info,
        );
      case BriefingDo.notOurs:
        final db = await PortalDatabase.shared();
        final id = action.target!;
        final user = db.deadline(id)?.user ?? DeadlineUser(deadlineId: id);
        db.saveDeadlineUser(user.copyWith(dismissed: true));
        await _countAgenda();
        if (!mounted) return;
        showNotice(
          context,
          'Süre listeden kaldırıldı',
          actionLabel: 'Geri al',
          onAction: () {
            final now = db.deadline(id)?.user;
            if (now != null) {
              db.saveDeadlineUser(now.copyWith(dismissed: false));
            }
            unawaited(_countAgenda());
          },
        );
      case BriefingDo.addDeadline:
        final kept = await askAgendaItem(
          context,
          day: DateTime.now(),
          kind: 'deadline',
          caseKey: key,
        );
        if (kept == null) return;
        (await PortalDatabase.shared()).saveAgenda(kept);
        await _countAgenda();
        if (mounted) {
          showNotice(
            context,
            'Süre ajandanıza eklendi',
            kind: NoticeKind.success,
          );
        }
    }
  }

  /// "Okundu say": a case's new documents looked at, UYAP's notifications
  /// marked in Folio, the rest put aside on this page.
  Future<void> _briefingRead(List<BriefingItem> items) async {
    final db = await PortalDatabase.shared();
    setBriefingDone(db, [for (final i in items) ...i.dismiss]);
    final read = {
      for (final i in items)
        if (i.read.isNotEmpty) ?i.caseKey: i.read,
    };
    final store = UyapCaseStore.instance;
    // By the records, not the portfolio: a case can be kept without it, or
    // with its court written otherwise.
    for (final (r, _)
        in read.isEmpty
            ? const <(UyapCaseRecord, int)>[]
            : await store.cases(counted: false)) {
      final key = caseKey(r.number, r.court);
      final keys = read[key];
      if (keys == null) continue;
      try {
        final left = await store.seenOf(r.court, r.number, keys);
        if (left == 0) {
          db.markSeen(key);
        } else if (left != null) {
          db.noteChange(key, fresh: left);
        }
      } catch (_) {
        // Not written (a full disk): it stays new.
      }
    }
    final notices = [for (final i in items) ...i.notices];
    if (notices.isNotEmpty) {
      await PortalSync.instance.markNotices(notices, read: true);
    }
    await _countAgenda();
  }

  /// "Tamamlandı": the agenda's own row, taken back from the word of it.
  Future<void> _briefingDone(BriefingItem item) async {
    final row = item.agenda;
    if (row == null) return;
    final db = await PortalDatabase.shared();
    final undo = finishAgenda(db, row);
    await _countAgenda();
    if (!mounted) return;
    showNotice(
      context,
      'Tamamlandı',
      detail: row.title,
      kind: NoticeKind.success,
      actionLabel: 'Geri al',
      onAction: () {
        undo();
        unawaited(_countAgenda());
      },
    );
  }

  /// A message to the client of the case [key], of its [hearing] when it is
  /// from one, as their card writes one.
  Future<void> _messageClientOf(String key, String? hearing) async {
    final db = await PortalDatabase.shared();
    final entry = db
        .clientEntries(lawyer: _lawyerName)
        .where((e) => e.client != null && e.cases.any((c) => c.caseKey == key))
        .firstOrNull;
    if (!mounted || entry == null) return;
    final sent = await showDialog<ClientRecord>(
      context: context,
      builder: (_) => ClientMessageDialog(
        client: entry.client!,
        cases: entry.cases,
        ids: entry.ids,
        database: db,
        lawyer: _lawyerName,
        person: OfficeNetwork.instance.me,
        seesMoney: OfficeNetwork.instance.seesMoney,
        caseKey: key,
        hearing: hearing,
      ),
    );
    if (sent != null) db.saveClientRecord(sent);
  }

  /// The desktop's first page, the briefing
  /// (docs/design/brifing-taslak.html).
  Widget _desktopHome() => DesktopHome(
    name: _lawyerName,
    recent: _recentDocuments.files,
    office: _office,
    onSearch: (text) async {
      await _selectGroup('all');
      if (!mounted) return;
      _searchController.text = text;
      _library.setQuery(text);
    },
    search: _globalSearch,
    onFound: _openFound,
    onShowCases: _showCases,
    onOpen: (file) => unawaited(_openRecent(file)),
    onEdit: (file) => unawaited(_openRecent(file, edit: _editsAt(file))),
    onSendUyap: (file) async {
      await _openRecent(file, edit: true);
      if (!mounted) return;
      showNotice(
        context,
        'UYAP’a göndermek için belgeyi imzalayın',
        detail:
            'Editörde “UYAP’a gönder” belgeyi imzalatır ve dosyasına gönderir.',
      );
    },
    onArchive: () => unawaited(_selectGroup('all')),
    onDrafts: () => unawaited(_openRecovery()),
    onAgenda: () => unawaited(_selectGroup('agenda')),
    onUets: () => unawaited(_selectGroup('uets')),
    briefing: _briefing,
    onDevices: () => unawaited(_selectGroup('senkron')),
    onRefresh: () => unawaited(_countAgenda()),
    onNewDocument: () => unawaited(_newDocument()),
    onOpenToEdit: () => unawaited(_pickFiles(edit: true)),
    onScan: DocumentScan.available ? () => unawaited(_scanToPdf()) : null,
    onJoinLive: () => unawaited(_joinRemote()),
    onShareLive: () => unawaited(_liveHub(join: false)),
    onShareLiveFile: (file) => unawaited(_shareLive(file)),
  );

  /// The first page in [room]: beside a book-held Fold's hinge, or with
  /// large type on a small tablet, there is a phone's room and no more.
  Widget _homeFor(double room) {
    final type = MediaQuery.textScalerOf(context).scale(14) / 14;
    return room / math.max(1.0, type) < 620 ? _mobileHome() : _desktopHome();
  }

  Widget _agendaPage() => AgendaPage(
    key: ValueKey('agenda-$_agendaDay-$_agendaHearing'),
    showDay: _agendaDay,
    showHearing: _agendaHearing,
    lawyer: _lawyerName,
    onChanged: () => unawaited(_countAgenda()),
    onPetition: _agendaPetition,
    onOpenCase: _openPortalCase,
    onOpenNotice: (id) {
      _uetsFocus = id;
      unawaited(_selectGroup('uets'));
    },
  );

  /// The agenda at the record [uid] names (LifeosAgenda.uidOf): a hearing
  /// chosen, a deadline's or a task's day; the agenda alone when [uid] is
  /// null or names nothing kept. `--ajanda` and the agenda's notifications
  /// both come here.
  Future<void> openAgenda(String? uid) async {
    ({DateTime day, String? hearing})? found;
    if (uid != null) {
      try {
        found = LifeosAgenda.find(
          await PortalDatabase.shared(),
          uid,
          DateTime.now(),
          // A hearing moved since LifeOS was given its uid.
          ids: await LifeosAgendaIds.read(await LifeosAgendaIds.file()),
        );
      } catch (_) {}
    }
    if (!mounted) return;
    _agendaDay = found?.day;
    _agendaHearing = found?.hearing;
    await _selectGroup('agenda', asked: found != null);
  }

  /// The notice the UETS page opens on, when a deadline led there.
  String? _uetsFocus;

  Widget _uetsPage() => UetsPage(
    key: ValueKey('uets-${_uetsFocus ?? ''}'),
    initialNotice: _uetsFocus,
    onChanged: () => unawaited(_countAgenda()),
    onOpenCase: _openPortalCase,
    onOpenFile: (path) =>
        unawaited(_addFiles([path], index: false, external: true)),
  );

  /// A word clicked: its case's page, or the notifications', and read.
  final _caseNews = CaseNewsTeller(PortalDatabase.shared);

  Future<void> _openToldNotice(String payload) async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      try {
        await windowManager.show();
        await windowManager.focus();
      } catch (_) {}
    }
    // The agenda's alarms: as `--ajanda <uid>` opens it.
    if (payload.startsWith('ajanda:')) {
      await openAgenda(payload.substring(7));
      return;
    }
    // Documents new to one case: the case; to many, the portfolio.
    if (payload.startsWith('evrak:')) {
      if (!mounted) return;
      final key = payload.substring(6);
      if (key.isEmpty) {
        await _selectGroup('uyap');
      } else {
        _openPortalCase(key);
      }
      return;
    }
    // The office's words: their pages.
    for (final (prefix, group) in const [
      ('mesaj:', 'mesajlar'),
      ('gorev:', 'gorevler'),
      ('muvekkil:', 'muvekkiller'),
      ('buro:', 'buro'),
    ]) {
      if (payload.startsWith(prefix)) {
        if (mounted) await _selectGroup(group);
        return;
      }
    }
    final signature = payload.startsWith('notice:')
        ? payload.substring(7)
        : null;
    final db = await PortalDatabase.shared();
    final notice = signature == null
        ? null
        : db.uyapNotices().where((n) => n.signature == signature).firstOrNull;
    if (notice != null && !notice.read) {
      unawaited(PortalSync.instance.markNotices([notice], read: true));
    }
    if (!mounted) return;
    if (notice?.caseKey != null) {
      _openPortalCase(notice!.caseKey!);
      return;
    }
    _noticeFocus = signature;
    await _selectGroup('bildirim');
  }

  /// The notification the notifications' page opens on, when the
  /// desktop's word of it was clicked.
  String? _noticeFocus;

  Widget _noticesPage() => UyapNoticesPage(
    key: ValueKey('notices-${_noticeFocus ?? ''}'),
    initialNotice: _noticeFocus,
    onChanged: () => unawaited(_countAgenda()),
    onOpenCase: _openPortalCase,
  );

  /// Dava Dosyalarım (docs/design/uyap-portfoy-taslak.png): the whole
  /// portfolio, and a case's own page as `uyap:<the portal's key>`.
  Widget _uyapPage() {
    final key = _group.startsWith('uyap:') ? _group.substring(5) : null;
    if (key == null) {
      return PortfolioPage(
        key: ValueKey('portfolio-${_portfolioQuery ?? ''}'),
        lawyer: _lawyerName,
        initialQuery: _portfolioQuery,
        onShowCase: (key) => setState(() {
          _caseAsked = null;
          _group = 'uyap:$key';
        }),
      );
    }
    final asked = _caseAsked;
    return CaseDetailPage(
      onOpenClient: (name) => unawaited(_openClientNamed(name)),
      key: ValueKey('case-$key-${asked?.parties}-${asked?.document}'),
      caseKey: key,
      lawyer: _lawyerName,
      showParties: asked?.parties ?? false,
      showDocument: asked?.document,
      onBack: () {
        final client = _caseFromClient;
        setState(() {
          _caseAsked = null;
          _caseFromClient = null;
          if (client != null) {
            // Back to the card it was opened from.
            _clientAsked = client;
            _group = 'muvekkiller';
          } else {
            _group = 'uyap';
          }
        });
        unawaited(_countAgenda());
      },
      onOpen: (file) =>
          unawaited(_addFiles([file.path], index: false, external: true)),
      onOpenPath: (path) =>
          unawaited(_openRecent(EvrakFile.fromPath(path), edit: true)),
      onSaved: (_) =>
          unawaited(searchUyapFolder(_library).catchError((Object _) => false)),
      onNewPetition: (link) => unawaited(_newDocument(forCase: link)),
      onAiChat: AiAssistant.shown
          ? (chatId, record) => _openAi(chat: chatId, kase: record)
          : null,
    );
  }

  /// The Yapay zekâ page, at [chat], or at a new conversation of [kase].
  void _openAi({String? chat, UyapCaseRecord? kase}) {
    setState(() {
      _aiChat = chat;
      _aiCase = chat == null ? kase : null;
      _aiVersion++;
    });
    unawaited(_selectGroup('yapayzeka'));
  }

  void _openConvertDialog({List<EvrakFile>? specificFiles}) {
    final files =
        specificFiles ?? (_selectedFile == null ? [] : [_selectedFile!]);
    if (files.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ConvertDialog(files: List.of(files)),
    );
  }

  void _showStatus() => showDialog<void>(
    context: context,
    builder: (_) => IndexStatusDialog(library: _library),
  );

  /// [forCase]: a petition begun from a UYAP case's page, a UDF written for
  /// that case; no choice of format is asked for.
  Future<void> _newDocument({UyapCaseLink? forCase}) async {
    if (_choosingNewDocument) return;
    _choosingNewDocument = true;
    try {
      final format = forCase != null
          ? EvrakFormat.udf
          : await showDialog<EvrakFormat>(
              context: context,
              builder: (_) => const NewDocumentDialog(),
            );
      if (format == null || !mounted || !await _leaveEditor()) return;
      setState(() {
        _newCase = forCase;
        _newFormat = format;
        _newDocumentVersion++;
        _newRecovery = null;
        _recoverySource = null;
        _editorPanelsVisible = false;
        _newEditorOpened = true;
        _isNewDocument = true;
        _showLibrary = false;
      });
    } finally {
      _choosingNewDocument = false;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 1050;
      // A new page, a document opened or the editor entered: the headings
      // a scrolled list folded away are shown again.
      final place =
          '$_showLibrary|$_group|$_mobileArchive|${_selectedFile?.path}|$_isEditorMode';
      if (place != _chromePlace) {
        _chromePlace = place;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => ScrollChrome.show(),
        );
      }
      final mobile =
          constraints.maxWidth < 700 ||
          (constraints.maxHeight < 500 && constraints.maxWidth < 1000);
      final editing = !_showLibrary && (_isNewDocument || _isEditorMode);
      // Full screen means the page and nothing else, on a desktop as much
      // as on a phone: in the editor the panel goes with its panels.
      final hidePanel = editing
          ? !_editorPanelsVisible
          : (_fullScreen || (!_showLibrary && _previewExpanded));
      final folded = _panelFolded(compact, constraints.maxWidth);
      _panelFixed = compact || !_showLibrary;
      if (!folded || mobile) _panelPeek = _panelTapped = false;
      final scheme = Theme.of(context).colorScheme;
      final mobileHome = mobile && (!_mobileArchive || _group == 'home');
      // Typing on a phone held on its side, or with large type: the keyboard
      // leaves too little for the heading, the search field, its filters,
      // the index line and a result. The heading and the index line step
      // aside until the keyboard goes.
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final cramped =
          mobile &&
          keyboard > 0 &&
          MediaQuery.sizeOf(context).height - keyboard <
              300 *
                  math.max(
                    1.0,
                    MediaQuery.textScalerOf(context).scale(14) / 14,
                  );
      final hinge = separatingHinge(MediaQuery.of(context));
      final hingeRoom = hinge == null || mobile
          ? null
          : hinge.right - MediaQuery.paddingOf(context).left;
      // The new-document button's name, by the room the page has at the
      // reader's text size: in full, shortened, or none (the icon alone).
      final pageRoom =
          (constraints.maxWidth - (hingeRoom ?? 0)) /
          math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14);
      final newLabel = pageRoom >= 900
          ? 'Yeni belge oluştur'
          : pageRoom >= 480
          ? 'Yeni belge'
          : null;
      return PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _back();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(
              LogicalKeyboardKey.keyK,
              control: true,
            ): () async {
              if (!await _leaveEditor() || !context.mounted) return;
              if (mobile) {
                setState(() {
                  if (_group == 'home') _group = 'all';
                  _mobileArchive = true;
                  _showLibrary = true;
                });
              }
              if (!_showLibrary &&
                  (editing ||
                      _previewExpanded ||
                      MediaQuery.sizeOf(context).width < 900)) {
                setState(() {
                  _showLibrary = true;
                  _previewExpanded = false;
                });
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _searchFocus.requestFocus();
              });
            },
            const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                _pickFiles,
            const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                _newDocument,
            // Escape only comes out of the editor. This goes both ways, which
            // is what reading and correcting a document in turn asks for.
            const SingleActivator(
              LogicalKeyboardKey.keyE,
              control: true,
              // Shift, because Ctrl+E centres a paragraph in every
              // word processor there is, and this one is no exception.
              shift: true,
            ): () async {
              final file = _selectedFile;
              if (file == null || !file.format.canEdit) return;
              await _toggleEditor(file);
            },
            // The next and previous document without going back to the list.
            const SingleActivator(
              LogicalKeyboardKey.arrowRight,
              alt: true,
            ): () =>
                _stepFile(true),
            const SingleActivator(
              LogicalKeyboardKey.arrowLeft,
              alt: true,
            ): () =>
                _stepFile(false),
            // The editor prints what is being written; this, what is shown.
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): () {
              final file = _selectedFile;
              if (_isEditorMode || file == null || !canPrint(file)) return;
              _printCurrent();
            },
            const SingleActivator(LogicalKeyboardKey.f1): _showShortcuts,
            const SingleActivator(LogicalKeyboardKey.slash, control: true):
                _showShortcuts,
          },
          child: Focus(
            autofocus: true,
            child: DropZoneOverlay(
              // Pages that take what is dropped themselves.
              enabled: !const {'senkron', 'buro', 'mesajlar'}.contains(_group),
              onFilesDropped: _addFiles,
              child: Scaffold(
                drawer: mobile ? _mobileDrawer(mobileHome) : null,
                // A document's own edge strip goes back; the menu's drag
                // from the same edge took the swipe and opened the menu.
                drawerEnableOpenDragGesture: _showLibrary,
                body: Actions(
                  actions: {
                    DismissIntent: CallbackAction<DismissIntent>(
                      onInvoke: (_) {
                        if (widget.onEscape != null) {
                          widget.onEscape!();
                        } else {
                          escapeBack();
                        }
                        return null;
                      },
                    ),
                  },
                  child: SafeArea(
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            // The panel's room: it is drawn over it, and
                            // over the page while it is looked into.
                            if (!mobile && !hidePanel)
                              AnimatedContainer(
                                key: const ValueKey('panel-room'),
                                duration: const Duration(milliseconds: 160),
                                curve: Curves.easeOutCubic,
                                // A hinge across the window, or a Fold held
                                // half open like a book: the page starts on
                                // the far side of it, not under it.
                                width: math.max(
                                  folded
                                      ? LibrarySidebar.foldedWidth
                                      : LibrarySidebar.openWidth,
                                  hingeRoom ?? 0,
                                ),
                              ),
                            Expanded(
                              child: Column(
                                children: [
                                  if (_showLibrary && mobileHome)
                                    FoldingChrome(
                                      child: Container(
                                        height: 56,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: scheme.surface,
                                          border: Border(
                                            bottom: BorderSide(
                                              color: scheme.outlineVariant,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Builder(
                                              builder: (context) => IconButton(
                                                key: const ValueKey(
                                                  'mobile-menu',
                                                ),
                                                tooltip: 'Menü',
                                                onPressed: () =>
                                                    Scaffold.of(context)
                                                        .openDrawer(),
                                                icon: const Icon(
                                                  Icons.menu_rounded,
                                                ),
                                              ),
                                            ),
                                            const Expanded(
                                              child: _PhoneTitle(),
                                            ),
                                            IconButton(
                                              key: const ValueKey(
                                                'phone-search-open',
                                              ),
                                              tooltip: 'Ara',
                                              onPressed: () =>
                                                  unawaited(_searchOnPhone()),
                                              icon: const Icon(
                                                Icons.search_rounded,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip:
                                                  'Kurtarılabilir taslaklar',
                                              onPressed: _openRecovery,
                                              icon: const Icon(
                                                Icons.restore_rounded,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Ayarlar',
                                              onPressed: _openSettings,
                                              icon: const Icon(
                                                Icons.settings_outlined,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  // The agenda and UETS fill the page with their
                                  // own heading; on a phone the menu button stays.
                                  // Dava Dosyalarım, a case's page and the
                                  // office's network bring their own bar on a
                                  // phone. On a computer too, Dava Dosyalarım
                                  // and a case's page have their own heading:
                                  // the library's bar is not theirs.
                                  if (_showLibrary &&
                                      !mobileHome &&
                                      !cramped &&
                                      (mobile
                                          ? _group != 'images' &&
                                                _group != 'buro' &&
                                                _group != 'senkron' &&
                                                _group != 'gelenler' &&
                                                _group != 'gorevler' &&
                                                _group != 'muvekkiller' &&
                                                _group != 'mesajlar' &&
                                                !_isUyapGroup(_group)
                                          : !_isFullPage(_group) &&
                                                !_isUyapGroup(_group)))
                                    FoldingChrome(
                                      // On a phone the heading folds away while
                                      // a page's list is scrolled.
                                      enabled: mobile,
                                      child: Container(
                                        height: 72,
                                        padding: EdgeInsets.symmetric(
                                          horizontal: mobile ? 8 : 24,
                                        ),
                                        decoration: BoxDecoration(
                                          color: scheme.surface,
                                          border: Border(
                                            bottom: BorderSide(
                                              color: scheme.outlineVariant,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            if (mobile)
                                              Builder(
                                                builder: (context) =>
                                                    IconButton(
                                                      tooltip: 'Menü',
                                                      onPressed: () =>
                                                          Scaffold.of(context)
                                                              .openDrawer(),
                                                      icon: const Icon(
                                                        Icons.menu_rounded,
                                                      ),
                                                    ),
                                              ),
                                            // On a narrow phone with large
                                            // type the name gives way to the
                                            // buttons, not the other way.
                                            Flexible(
                                              flex: 1000,
                                              child: Text(
                                                compact
                                                    ? 'LifeOS Folio'
                                                    : 'Kütüphane',
                                                maxLines: 1,
                                                softWrap: false,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            SizedBox(width: mobile ? 4 : 12),
                                            if (!compact)
                                              Text(
                                                '/  ${_showLibrary
                                                    ? _isUyapGroup(_group)
                                                          ? 'Dava Dosyalarım'
                                                          : 'Evrak arşivi'
                                                    : _isNewDocument
                                                    ? _newTitle
                                                    : 'Önizleme'}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            const Spacer(),
                                            // On a phone the bar is full; the
                                            // pages under it have their own.
                                            if (!mobile)
                                              HelpButton(
                                                _showLibrary &&
                                                        _isUyapGroup(_group)
                                                    ? Help.portfolio
                                                    : Help.library,
                                              ),
                                            if (_files.isNotEmpty)
                                              PopupMenuButton<int>(
                                                tooltip: 'Açık evraklar',
                                                icon: const Icon(
                                                  Icons.tab_outlined,
                                                  size: 20,
                                                ),
                                                onSelected: (i) =>
                                                    _selectFile(_files[i]),
                                                itemBuilder: (_) => [
                                                  for (
                                                    var i = 0;
                                                    i < _files.length;
                                                    i++
                                                  )
                                                    PopupMenuItem(
                                                      value: i,
                                                      child: Text(
                                                        _files[i].name,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            if (mobile)
                                              IconButton(
                                                tooltip: 'Dosya aç',
                                                onPressed: _pickFiles,
                                                icon: const Icon(
                                                  Icons.upload_file_outlined,
                                                ),
                                              ),
                                            if (!mobile &&
                                                (Platform.isLinux ||
                                                    Platform.isWindows ||
                                                    Platform.isMacOS))
                                              IconButton(
                                                tooltip:
                                                    'UYAP Devam Eden İşlemler',
                                                onPressed: () => showDialog<void>(
                                                  context: context,
                                                  builder: (_) =>
                                                      const UyapOperationsDialog(),
                                                ),
                                                icon: const Icon(
                                                  Icons
                                                      .pending_actions_outlined,
                                                ),
                                              ),
                                            IconButton(
                                              tooltip:
                                                  'Kurtarılabilir taslaklar',
                                              onPressed: _openRecovery,
                                              icon: Badge(
                                                isLabelVisible:
                                                    _recoveryCount > 0,
                                                label: Text('$_recoveryCount'),
                                                child: const Icon(
                                                  Icons.restore_rounded,
                                                ),
                                              ),
                                            ),
                                            if (!mobile)
                                              IconButton(
                                                tooltip: 'İndeksi güncelle',
                                                onPressed: _library.ready
                                                    ? () => _library.refresh()
                                                    : null,
                                                icon: const Icon(
                                                  Icons.refresh_rounded,
                                                  size: 20,
                                                ),
                                              ),
                                            SizedBox(width: mobile ? 0 : 12),
                                            // A tablet's width or large type:
                                            // the shorter name leaves the
                                            // page's own name its room.
                                            if (!mobile)
                                              Tooltip(
                                                message: 'Yeni belge oluştur',
                                                child: newLabel == null
                                                    // Narrower still, beside a
                                                    // hinge: the icon alone.
                                                    ? IconButton.filled(
                                                        key: const ValueKey(
                                                          'new-document',
                                                        ),
                                                        onPressed: _newDocument,
                                                        icon: const Icon(
                                                          Icons
                                                              .note_add_outlined,
                                                          size: 18,
                                                        ),
                                                      )
                                                    : FilledButton.icon(
                                                        key: const ValueKey(
                                                          'new-document',
                                                        ),
                                                        onPressed: _newDocument,
                                                        icon: const Icon(
                                                          Icons
                                                              .note_add_outlined,
                                                          size: 16,
                                                        ),
                                                        label: Text(
                                                          newLabel,
                                                          maxLines: 1,
                                                          softWrap: false,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 12,
                                                              ),
                                                        ),
                                                      ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  // The gallery and the UYAP cases bring their own
                                  // headings; the archive's search field and type
                                  // filters have nothing to offer either.
                                  if (_showLibrary &&
                                      !mobileHome &&
                                      _group != 'images' &&
                                      !_isUyapGroup(_group) &&
                                      !_isFullPage(_group))
                                    FoldingChrome(
                                      enabled: mobile,
                                      child: _searchArea(
                                        compact,
                                        cramped: cramped,
                                      ),
                                    ),
                                  if (_showLibrary &&
                                      !mobileHome &&
                                      _library.error != null)
                                    Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 24,
                                      ),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: scheme.error.withValues(
                                          alpha: .08,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.info_outline,
                                            color: scheme.error,
                                            size: 16,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              _library.error!,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: scheme.error,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: _showStatus,
                                            child: const Text('Ayrıntılar'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  Expanded(
                                    key: const ValueKey('workspace-area'),
                                    child: ChromeScrollWatcher(
                                      enabled: mobile,
                                      child: LayoutBuilder(
                                        builder: (context, box) => Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            TransitionPane(
                                              visible: _showLibrary,
                                              child: mobileHome
                                                  ? _mobileHome()
                                                  : _group == 'images'
                                                  ? _gallery(mobile)
                                                  : _isUyapGroup(_group)
                                                  ? _uyapPage()
                                                  : _group == 'home'
                                                  ? _homeFor(box.maxWidth)
                                                  : _group == 'agenda'
                                                  ? _agendaPage()
                                                  : _group == 'uets'
                                                  ? _uetsPage()
                                                  : _group == 'bildirim'
                                                  ? _noticesPage()
                                                  : _group == 'buro'
                                                  ? const OfficeNetworkPage()
                                                  : _group == 'gelenler'
                                                  ? InboxPage(
                                                      onOpenFolder: (dir) =>
                                                          unawaited(
                                                            _addFiles([dir]),
                                                          ),
                                                      onSearchable:
                                                          _inboxSearchable,
                                                      onOpen: (path) =>
                                                          unawaited(
                                                            _openRecent(
                                                              EvrakFile.fromPath(
                                                                path,
                                                              ),
                                                            ),
                                                          ),
                                                    )
                                                  : _group == 'senkron'
                                                  ? SyncPage(
                                                      archiveFolders: () => [
                                                        for (final s
                                                            in _library.sources)
                                                          if (s.folder) s.path,
                                                      ],
                                                    )
                                                  : _group == 'gorevler'
                                                  ? const TasksPage()
                                                  : _group == 'yapayzeka'
                                                  ? AiPage(
                                                      key: ValueKey(
                                                        'ai-$_aiVersion',
                                                      ),
                                                      openChat: _aiChat,
                                                      startCase: _aiCase,
                                                      onOpenPath: (path) =>
                                                          unawaited(
                                                            _openRecent(
                                                              EvrakFile.fromPath(
                                                                path,
                                                              ),
                                                              edit: true,
                                                            ),
                                                          ),
                                                    )
                                                  : _group == 'kasa' &&
                                                        !OfficeNetwork
                                                            .instance
                                                            .seesMoney
                                                  ? const Center(
                                                      child: Text(
                                                        'Kasayı büroda yöneticiler '
                                                        've yetki verilenler görür.',
                                                      ),
                                                    )
                                                  : _group == 'kasa'
                                                  ? CashPage(
                                                      lawyer: _lawyerName,
                                                      person: OfficeNetwork
                                                          .instance
                                                          .me,
                                                      onOpenClient: (key) {
                                                        _clientAsked = key;
                                                        unawaited(
                                                          _selectGroup(
                                                            'muvekkiller',
                                                          ),
                                                        );
                                                      },
                                                    )
                                                  : _group == 'muvekkiller'
                                                  ? ClientsPage(
                                                      key: ValueKey(
                                                        'clients-$_clientAsked',
                                                      ),
                                                      open: _clientAsked,
                                                      lawyer: _lawyerName,
                                                      onEdit: (path) =>
                                                          unawaited(
                                                            _addFiles(
                                                              [path],
                                                              index: false,
                                                              external: true,
                                                              edit: true,
                                                            ),
                                                          ),
                                                      person: OfficeNetwork
                                                          .instance
                                                          .me,
                                                      seesMoney: OfficeNetwork
                                                          .instance
                                                          .seesMoney,
                                                      inOffice:
                                                          OfficeNetwork
                                                              .instance
                                                              .ledger
                                                              .officeId !=
                                                          null,
                                                      onOpenCase:
                                                          (
                                                            key,
                                                            client,
                                                          ) => unawaited(
                                                            _selectGroup(
                                                              'uyap:$key',
                                                            ).then((_) {
                                                              if (_group ==
                                                                  'uyap:$key') {
                                                                _caseFromClient =
                                                                    client;
                                                              }
                                                            }),
                                                          ),
                                                    )
                                                  : _group == 'mesajlar'
                                                  ? const MessagesPage()
                                                  : _group == 'ayarlar'
                                                  ? _settingsPage()
                                                  : _overview(),
                                            ),
                                            TransitionPane(
                                              visible: !_showLibrary,
                                              child: Row(
                                                children: [
                                                  if (box.maxWidth >= 800 &&
                                                      !_fullScreen &&
                                                      (editing
                                                          ? _editorPanelsVisible
                                                          : !_previewExpanded))
                                                    SizedBox(
                                                      width: 300,
                                                      child: Column(
                                                        children: [
                                                          _previewSearch(),
                                                          _resultHeading(true),
                                                          Expanded(
                                                            child: _results(
                                                              true,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  if (box.maxWidth >= 800 &&
                                                      !_fullScreen &&
                                                      (editing
                                                          ? _editorPanelsVisible
                                                          : !_previewExpanded))
                                                    VerticalDivider(
                                                      width: 1,
                                                      color:
                                                          scheme.outlineVariant,
                                                    ),
                                                  Expanded(
                                                    child: Stack(
                                                      fit: StackFit.expand,
                                                      children: [
                                                        Offstage(
                                                          offstage:
                                                              _isNewDocument,
                                                          child:
                                                              _selectedFile ==
                                                                  null
                                                              ? const SizedBox.shrink()
                                                              : _buildWorkspace(
                                                                  context,
                                                                  _selectedFile!,
                                                                ),
                                                        ),
                                                        if (_newEditorOpened)
                                                          Offstage(
                                                            offstage:
                                                                !_isNewDocument,
                                                            child: Column(
                                                              children: [
                                                                Padding(
                                                                  padding:
                                                                      const EdgeInsets.symmetric(
                                                                        horizontal:
                                                                            18,
                                                                        vertical:
                                                                            10,
                                                                      ),
                                                                  child: Row(
                                                                    children: [
                                                                      Text(
                                                                        _newTitle,
                                                                        style: const TextStyle(
                                                                          fontWeight:
                                                                              FontWeight.w700,
                                                                        ),
                                                                      ),
                                                                      // The editor's ribbon tabs, after the name: the
                                                                      // editor is told they are here (hostTabs).
                                                                      if (MediaQuery.sizeOf(
                                                                                context,
                                                                              ).width >=
                                                                              700 &&
                                                                          _newRecovery?.format !=
                                                                              'spreadsheet-draft' &&
                                                                          _newRecovery?.format !=
                                                                              'xlsx' &&
                                                                          _newRecovery?.format !=
                                                                              'text-draft') ...[
                                                                        const SizedBox(
                                                                          width:
                                                                              18,
                                                                        ),
                                                                        const EditorRibbonTabs(
                                                                          height:
                                                                              36,
                                                                        ),
                                                                      ],
                                                                      const Spacer(),
                                                                      if (!mobile)
                                                                        _editorPanelButton(),
                                                                      IconButton(
                                                                        tooltip: 'Arşive dön',
                                                                        onPressed:
                                                                            _goLibrary,
                                                                        icon: const Icon(
                                                                          Icons
                                                                              .close,
                                                                          size:
                                                                              18,
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                                Expanded(
                                                                  child:
                                                                      _newRecovery?.format ==
                                                                              'spreadsheet-draft' ||
                                                                          _newRecovery?.format == 'xlsx'
                                                                      ? SpreadsheetEditor(
                                                                          path:
                                                                              _recoverySource,
                                                                          recovery:
                                                                              _newRecovery,
                                                                          draft:
                                                                              _newDraft,
                                                                          onSaved:
                                                                              _saved,
                                                                          key: ValueKey(
                                                                            'new-sheet_$_newDocumentVersion',
                                                                          ),
                                                                        )
                                                                      : _newRecovery?.format == 'text-draft'
                                                                      ? PlainTextEditor(
                                                                          key: ValueKey(
                                                                            'new-text_$_newDocumentVersion',
                                                                          ),
                                                                          path:
                                                                              _recoverySource ??
                                                                              _newRecovery!.sourcePath ??
                                                                              'Kurtarılan belge.txt',
                                                                          recovery:
                                                                              _newRecovery,
                                                                          draft:
                                                                              _newDraft,
                                                                          onSaved:
                                                                              _saved,
                                                                        )
                                                                      : EditorWidget(
                                                                          hostTabs:
                                                                              MediaQuery.sizeOf(
                                                                                context,
                                                                              ).width >=
                                                                              700,
                                                                          fileHost:
                                                                              _editorFileHost,
                                                                          library:
                                                                              _library,
                                                                          onSigned:
                                                                              _signed,
                                                                          recovery:
                                                                              _newRecovery,
                                                                          initialFilePath:
                                                                              _recoverySource,
                                                                          initialFormat:
                                                                              _recoverySource == null
                                                                              ? (_newRecovery == null ? _newFormat : null)
                                                                              : EvrakFormat.fromExtension(_recoverySource!.split('.').last),
                                                                          draft:
                                                                              _newDraft,
                                                                          onSaved:
                                                                              _saved,
                                                                          uyapCase:
                                                                              _newCase,
                                                                          isActive:
                                                                              !_showLibrary &&
                                                                              _isNewDocument,
                                                                          key: ValueKey(
                                                                            'new-document_$_newDocumentVersion',
                                                                          ),
                                                                        ),
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  // The archive's line is the archive's; on a
                                  // phone or a tablet the office's pages and
                                  // the first one have the screen.
                                  if (_showLibrary &&
                                      !mobileHome &&
                                      !cramped &&
                                      !((mobile || _handheld) &&
                                          (_isOfficePage(_group) ||
                                              _group == 'home')))
                                    _statusBar(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        // Opened over the page by a tap: a tap beside it
                        // folds it again.
                        if (!mobile && !hidePanel && folded && _panelTapped)
                          Positioned.fill(
                            child: GestureDetector(
                              key: const ValueKey('sidebar-scrim'),
                              behavior: HitTestBehavior.opaque,
                              onTap: _foldPeek,
                              child: const ColoredBox(color: Color(0x33000000)),
                            ),
                          ),
                        if (!mobile && !hidePanel)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            child: _panel(folded),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _editorPanelButton() => IconButton(
    tooltip: _editorPanelsVisible ? 'Sol paneli gizle' : 'Sol paneli göster',
    icon: Icon(
      _editorPanelsVisible
          ? Icons.space_dashboard
          : Icons.space_dashboard_outlined,
      size: 20,
    ),
    onPressed: () =>
        setState(() => _editorPanelsVisible = !_editorPanelsVisible),
  );

  /// The panel folded to its icons on the UYAP pages, for the documents'
  /// room; [toggle] gives the button that widens it there.
  Widget _sidebar(bool compact, {bool open = true}) => LibrarySidebar(
    onTogglePanel: () => _togglePanel(open),
    panelOpen: open,
    showBrand: !DesktopFrame.shown,
    library: _library,
    appearance: widget.appearance,
    compact: compact,
    group: _group,
    pickFiles: () {
      _closeDrawer();
      _pickFiles();
    },
    pickFolder: () {
      _closeDrawer();
      unawaited(_addFolder());
    },
    openSettings: () {
      _closeDrawer();
      _openSettings();
    },
    shareFolder: (path, {required office}) =>
        unawaited(_shareFolder(path, office: office)),
    showStatus: () {
      _closeDrawer();
      _showStatus();
    },
    selectGroup: (value) {
      _closeDrawer();
      _selectGroup(value);
    },
    uyapCases: [
      for (final (record, _) in _uyapCases)
        (record.key, record.number, record.court, record.fresh.length),
    ],
    uyapCount: _portfolioOpen,
    uyapFolder: UyapSettings.instance.folder,
    agendaToday: _agendaToday,
    uetsUnread: _uetsUnread,
    uyapNotices: _uyapNoticesUnread,
    messagesUnread: _officeUnread,
    office: _officeFounded,
    cash: OfficeNetwork.instance.seesMoney,
    inbox: OfficeInbox.instance.items.isEmpty
        ? null
        : OfficeInbox.instance.unread,
    tasksOpen: _officeTasks,
    uyapAvailable: true,
    showHome: true,
    uyapFresh: _uyapFresh,
    selectFolder: (id) async {
      _closeDrawer();
      if (!await _leaveEditor()) return;
      setState(() {
        // The folder's documents are the archive's, not the page's that
        // stood there.
        if (_isFullPage(_group) || _isUyapGroup(_group)) _group = 'all';
        _showLibrary = true;
        _mobileArchive = true;
      });
      _library.filter(folder: id);
    },
  );

  /// The phone's menu (docs/design/mobil-anasayfa-taslak.png).
  Widget _mobileDrawer(bool home) => MobileDrawer(
    group: _group,
    home: home,
    agendaToday: _agendaToday,
    uetsUnread: _uetsUnread,
    uyapNotices: _uyapNoticesUnread,
    messagesUnread: _officeUnread,
    office: _officeFounded,
    cash: OfficeNetwork.instance.seesMoney,
    inbox: OfficeInbox.instance.items.isEmpty
        ? null
        : OfficeInbox.instance.unread,
    tasksOpen: _officeTasks,
    uyapCases: _portfolioOpen ?? _uyapCases.length,
    onHome: () {
      _closeDrawer();
      _goHome();
    },
    onGroup: (value) {
      _closeDrawer();
      unawaited(_selectGroup(value));
    },
    onFolders: () {
      _closeDrawer();
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ArchiveFoldersPage(library: _library),
          ),
        ),
      );
    },
    onSettings: () {
      _closeDrawer();
      _openSettings();
    },
    onConnectMobile: () async {
      _closeDrawer();
      // Connecting reads nothing (docs/uyap-hedef-harita.md §5).
      final sync = PortalSync.instance;
      if (!sync.mobile.connected) {
        await connectUyapMobile(context, api: sync.mobile);
      }
    },
    onConnectWeb: () {
      _closeDrawer();
      if (!PortalSync.instance.web.connected) {
        unawaited(connectUyapWeb(context));
      }
    },
    onConnectUets: () {
      _closeDrawer();
      final sync = PortalSync.instance;
      if (sync.uets.connected) {
        unawaited(sync.syncUets());
      } else {
        unawaited(connectUets(context, api: sync.uets, secrets: sync.secrets));
      }
    },
    onSyncComputer: () {
      _closeDrawer();
      unawaited(
        SyncPage.open(
          context,
          archiveFolders: () => [
            for (final s in _library.sources)
              if (s.folder) s.path,
          ],
        ),
      );
    },
  );

  void _closeDrawer() {
    _foldPeek();
    if (MediaQuery.sizeOf(context).width < 700) Navigator.of(context).pop();
  }

  Widget _searchArea(bool compact, {bool cramped = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: cramped
          ? const EdgeInsets.fromLTRB(16, 8, 16, 4)
          : const EdgeInsets.fromLTRB(24, 22, 24, 12),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            onChanged: (text) {
              setState(() => _showLibrary = true);
              _library.setQuery(text);
            },
            onSubmitted: (_) {
              _library.searchNow();
              _library.rememberQuery();
            },
            decoration: InputDecoration(
              hintText: 'Evrak adı veya içeriğinde ara…',
              prefixIcon: Icon(
                Icons.search_rounded,
                color: scheme.onSurfaceVariant,
                size: 22,
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_library.query.isNotEmpty)
                    IconButton(
                      tooltip: 'Aramayı temizle',
                      onPressed: () {
                        _searchController.clear();
                        _library.setQuery('');
                      },
                      icon: const Icon(Icons.close, size: 18),
                    )
                  else if (MediaQuery.sizeOf(context).width >= 700)
                    Padding(
                      padding: const EdgeInsets.only(right: 18),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: scheme.outlineVariant),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'Ctrl K',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: cramped ? 4 : 12),
          SearchControls(library: _library),
          if (_library.sourceId != null)
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.folder_outlined, size: 14),
                label: Text(
                  _library.sources
                          .where((s) => s.id == _library.sourceId)
                          .firstOrNull
                          ?.name ??
                      'Klasör',
                ),
                onDeleted: () => _library.filter(clearFolder: true),
              ),
            ),
        ],
      ),
    );
  }

  /// The gallery on its own, without the archive around it.
  ///
  /// A photograph has no text to search, no file type to filter by and no
  /// relevance to sort on. Leaving the archive's search field, its type chips
  /// and its sort chips above a wall of thumbnails takes a third of a phone
  /// screen to offer three things that mean nothing here.
  /// The phone's gallery (docs/design/mobil-galeri-taslak.png): its own
  /// heading, the photographs full screen, edited, made a PDF, shared or
  /// put in a UYAP case's folder.
  Widget _phoneGallery() => MobileGallery(
    hits: _library.hits,
    library: _library,
    hasMore: _library.hits.length < _library.matches,
    loadMore: () => _library.searchNow(more: true),
    pickFolder: () => DocumentIntents.picksFolders
        ? DocumentIntents.pickPictureFolder()
        : FilePicker.getDirectoryPath(
            dialogTitle: 'Galeriye eklenecek klasörü seçin',
          ),
    onScan: DocumentScan.available ? () => unawaited(_scanToPdf()) : null,
    onOpen: (index) => unawaited(
      PhotoViewerPage.open(
        context,
        files: [for (final h in _library.hits) h.file],
        initial: index,
        onShare: (file) => unawaited(_previewAction('share', file)),
        onPdf: (file) => _openConvertDialog(specificFiles: [file]),
        onEdit: _editPhoto,
        onToCase: (file) => unawaited(_photosToCase([file])),
      ),
    ),
    onMakePdf: (files) => _openConvertDialog(specificFiles: files),
    onShare: (files) => unawaited(_sharePhotos(files)),
    onToCase: (files) => unawaited(_photosToCase(files)),
  );

  /// The photograph edited, its copy written beside it and announced.
  Future<String?> _editPhoto(EvrakFile file) async {
    final path = await PhotoEditorPage.open(context, file.path);
    if (path != null) {
      _cropSaved(path);
      unawaited(_library.searchNow());
    }
    return path;
  }

  Future<void> _sharePhotos(List<EvrakFile> files) async {
    try {
      await FileActions.shareMany([for (final f in files) f.path]);
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Paylaşılamadı',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
    }
  }

  /// Photographs copied into a UYAP case's folder, where the case's
  /// documents are kept and searched.
  Future<void> _photosToCase(List<EvrakFile> files) async {
    if (_uyapCases.isEmpty) {
      showNotice(
        context,
        'Dava Dosyalarım boş',
        detail: 'Önce Dava Dosyalarım’a bir dosya ekleyin.',
      );
      return;
    }
    final record = await showModalBottomSheet<UyapCaseRecord>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Hangi dosyaya?',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              for (final (r, _) in _uyapCases)
                ListTile(
                  leading: const Icon(Icons.gavel_rounded),
                  title: Text(r.number),
                  subtitle: Text(r.court),
                  onTap: () => Navigator.pop(sheet, r),
                ),
            ],
          ),
        ),
      ),
    );
    if (record == null || !mounted) return;
    try {
      await UyapSettings.instance.load();
      final folder = Directory(
        p.join(
          UyapSettings.instance.folder,
          UyapCaseStore.caseFolderName(record),
        ),
      );
      await folder.create(recursive: true);
      for (final f in files) {
        await FileActions.copyToDirectory(f.path, folder.path);
      }
      if (!mounted) return;
      showNotice(
        context,
        '${files.length} resim ${record.number} dosyasına kopyalandı.',
        kind: NoticeKind.success,
      );
      unawaited(searchUyapFolder(_library).catchError((Object _) => false));
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Kopyalanamadı',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
    }
  }

  Widget _gallery(bool mobile) {
    if (mobile) return _phoneGallery();
    final scheme = Theme.of(context).colorScheme;
    final indexing = _library.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(mobile ? 6 : 24, 10, 12, 2),
          child: Row(
            children: [
              if (mobile)
                IconButton(
                  tooltip: 'Geri',
                  icon: const Icon(Icons.arrow_back_rounded, size: 22),
                  onPressed: () => setState(() => _mobileArchive = false),
                ),
              const Text(
                'Galeri',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.6,
                ),
              ),
              const Spacer(),
              Text(
                '${_library.matches} fotoğraf',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        // Scanning a camera roll takes a moment the first time; saying so is
        // better than a wall that fills in silently.
        if (indexing)
          Padding(
            padding: EdgeInsets.fromLTRB(mobile ? 14 : 24, 4, 24, 0),
            child: Row(
              children: [
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 9),
                Text(
                  'Fotoğraflar taranıyor…',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        Expanded(child: _results(mobile)),
      ],
    );
  }

  Widget _overview() {
    final scheme = Theme.of(context).colorScheme;
    return CollapsingOverview(
      header:
          (_library.query.isEmpty &&
              _library.sourceId == null &&
              MediaQuery.viewInsetsOf(context).bottom == 0 &&
              MediaQuery.sizeOf(context).height >= 650)
          ? Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // A page's name, as every other page has, not a slogan
                  // the size of a poster above the list it is for.
                  const Text(
                    'Evraklarınız',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Dosyalarınızı bulun, önizleyin ve uygun biçime dönüştürün.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (MediaQuery.sizeOf(context).width >= 700 &&
                      MediaQuery.sizeOf(context).height >= 650)
                    Row(
                      children: [
                        Expanded(
                          child: _stat(
                            Icons.folder_copy_outlined,
                            'Arşivdeki evrak',
                            '${_library.total}',
                            tone(const Color(0xFF6B8DED)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _stat(
                            Icons.manage_search_rounded,
                            'İçeriği aranabilir',
                            '${_library.searchable}',
                            tone(const Color(0xFF36B895)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _stat(
                            Icons.folder_outlined,
                            'Bağlı klasör',
                            '${_library.sources.where((s) => s.folder).length}',
                            tone(const Color(0xFFB395E3)),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            )
          : const SizedBox.shrink(),
      child: LayoutBuilder(
        builder: (context, box) {
          // With the keyboard up on a phone, or a phone on its side, what is
          // left under the search field holds the results or the filters
          // above them, not both: the filters give way, least used first,
          // and the results keep their room.
          final type = math.max(
            1.0,
            MediaQuery.textScalerOf(context).scale(14) / 14,
          );
          final recent = box.maxHeight >= 190 * type;
          final ordering = box.maxHeight >= 260 * type;
          final heading = box.maxHeight >= 120 * type;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Whatever stays above the results never takes their last
              // lines: on a narrow screen with large type the chips wrap
              // taller than any guess, and then scroll in their own room.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(0, box.maxHeight - 80 * type),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_library.query.isEmpty &&
                          (ordering ||
                              (recent && _library.recentQueries.isNotEmpty)))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (recent &&
                                  _library.recentQueries.isNotEmpty) ...[
                                Row(
                                  children: [
                                    const Icon(Icons.history_rounded, size: 15),
                                    const SizedBox(width: 7),
                                    const Expanded(
                                      child: Text(
                                        'Son aramalar',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _library.clearHistory,
                                      child: const Text(
                                        'Temizle',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final query
                                          in _library.recentQueries)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: ActionChip(
                                            label: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 240,
                                              ),
                                              child: Text(
                                                query,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            onPressed: () {
                                              _searchController.text = query;
                                              _library.setQuery(query);
                                            },
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (ordering)
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Tüm evraklar'),
                                      showCheckmark: false,
                                      selected: _library.sort != 'added',
                                      onSelected: (_) => _library.filter(
                                        ordering: 'relevance',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: const Text('Yeni eklenenler'),
                                      showCheckmark: false,
                                      selected: _library.sort == 'added',
                                      onSelected: (_) =>
                                          _library.filter(ordering: 'added'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      if (heading) _resultHeading(false),
                    ],
                  ),
                ),
              ),
              Expanded(child: _results(false)),
            ],
          );
        },
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.5,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultHeading(bool compact) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 24, 8, compact ? 12 : 24, 12),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(
              // One line, a little smaller where it must: beside the order
              // on a narrow phone with large type the word broke in two.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  _library.query.isEmpty
                      ? 'EVRAKLAR  ·  ${_library.matches}'
                      : '${_library.matches} sonuç',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: compact ? 11 : 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: _library.query.isEmpty ? .7 : 0,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (!compact)
              // On a narrow phone with large type the order's name is
              // shortened rather than pushed past the edge.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                child: DropdownButtonHideUnderline(
                  child: FolioSelect<String>(
                    value: _library.sort,
                    isDense: true,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'relevance',
                        child: Text(
                          'Alaka sırasına göre',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'newest',
                        child: Text(
                          'En yeni önce',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'added',
                        child: Text(
                          'Son eklenenler',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'oldest',
                        child: Text(
                          'En eski önce',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'name',
                        child: Text(
                          'Dosya adına göre',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (value) => _library.filter(ordering: value),
                  ),
                ),
              ),
            if (!compact && _files.isNotEmpty)
              PopupMenuButton<bool>(
                tooltip: 'Toplu dönüştür',
                icon: const Icon(Icons.transform_rounded, size: 18),
                onSelected: (visual) => _openConvertDialog(
                  specificFiles: _files
                      .where(
                        (f) =>
                            f.format.isVisual == visual &&
                            f.conversionTargets.isNotEmpty,
                      )
                      .toList(),
                ),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: false,
                    enabled: _files.any(
                      (f) =>
                          !f.format.isVisual && f.conversionTargets.isNotEmpty,
                    ),
                    child: const Text('Açık belgeleri dönüştür'),
                  ),
                  PopupMenuItem(
                    value: true,
                    enabled: _files.any(
                      (f) =>
                          f.format.isVisual && f.conversionTargets.isNotEmpty,
                    ),
                    child: const Text('Açık görselleri dönüştür'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// The archive looks different when it is showing photographs: a wall of
  /// thumbnails rather than a list of names, and its own folders to add and
  /// take away.
  Widget _results(bool compact) => _group == 'images' && _library.query.isEmpty
      ? GalleryView(
          library: _library,
          hits: _library.hits,
          compact: compact,
          selectedPath: _showLibrary ? null : _selectedFile?.path,
          hasMore: _library.hits.length < _library.matches,
          loadMore: () => _library.searchNow(more: true),
          onOpen: _selectFile,
          pickFolder: () => DocumentIntents.picksFolders
              ? DocumentIntents.pickPictureFolder()
              : FilePicker.getDirectoryPath(
                  dialogTitle: 'Galeriye eklenecek klasörü seçin',
                ),
        )
      : _list(compact);

  Widget _list(bool compact) => SearchResults(
    focusNode: compact ? _resultsFocus : _libraryResultsFocus,
    empty: _library.searchError == null
        ? null
        : Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_library.searchError!),
            ),
          ),
    hoverPreview: widget.appearance.hoverPreview,
    hits: _library.hits,
    query: _library.query,
    selectedPath: _showLibrary ? null : _selectedFile?.path,
    compact: compact,
    searching: _library.searching,
    hasMore: _library.hits.length < _library.matches,
    loadMore: () => _library.searchNow(more: true),
    onOpen: _selectFile,
    passages: _library.passages,
  );

  /// Listens to the indexing counters on its own, so they move without the
  /// whole page being built again.
  Widget _statusBar() => ListenableBuilder(
    listenable: _library.progress,
    builder: (context, _) => _statusBarContent(),
  );

  Widget _statusBarContent() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          if (_library.active)
            // How far it has come rather than a spinner: a spinner redraws
            // the window on every display refresh, 200 times a second on a
            // fast screen, for as long as the archive is scanned.
            SizedBox(
              width: 12,
              height: 12,
              child: _library.toProcess > 0
                  ? CircularProgressIndicator(
                      value: _library.processed / _library.toProcess,
                      strokeWidth: 1.5,
                      color: scheme.primary,
                      backgroundColor: scheme.outlineVariant,
                    )
                  : Icon(Icons.sync_rounded, size: 12, color: scheme.primary),
            )
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: tone(const Color(0xFF2CBA8C)),
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _library.active
                  ? '${_library.phase} · ${_library.processed} / ${_library.toProcess}'
                  : _library.cancelled
                  ? 'İndeksleme durduruldu'
                  : 'Yerel arşiv · ${_library.total} evrak',
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_library.query.isNotEmpty)
            Text(
              '${(_library.elapsedMicros / 1000).toStringAsFixed(1)} ms',
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: _showStatus,
            child: Text(
              _library.active ? 'İlerlemeyi gör' : 'İndeks durumu',
              style: const TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewSearch() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
    child: TextField(
      key: const ValueKey('preview-search'),
      controller: _searchController,
      focusNode: _showLibrary ? null : _searchFocus,
      style: const TextStyle(fontSize: 13),
      onChanged: _library.setQuery,
      onSubmitted: (_) {
        _library.searchNow();
        _library.rememberQuery();
      },
      decoration: InputDecoration(
        hintText: 'Belge veya içerik ara…',
        isDense: true,
        prefixIcon: const Icon(Icons.search_rounded, size: 19),
        suffixIcon: IconButton(
          tooltip: 'Arama ve filtreler',
          icon: const Icon(Icons.tune_rounded, size: 18),
          onPressed: _goLibrary,
        ),
      ),
    ),
  );

  /// PDFs are exported, never saved over, so Folio keeps no versions of them.
  bool _hasHistory(EvrakFile file) =>
      file.format.canEdit && file.format != EvrakFormat.pdf;

  /// The document's history: through the open editor, which knows the edits
  /// not saved yet, or else straight from the file.
  Future<void> _showHistory(EvrakFile file) async {
    final fromEditor = _activeDraft?.history;
    if (fromEditor != null) return fromEditor();
    await _previewHistory(file);
  }

  Future<void> _previewHistory(EvrakFile file) async {
    final path = file.path;
    final extension = p.extension(path).replaceFirst('.', '').toLowerCase();
    final entry = await showDocumentVersions(
      context,
      document: DocumentHistory.documentKey(path),
      title: file.name,
      currentText: () => documentFileText(path),
      restoreLabel: 'Bu sürüme dön',
      restoreHint:
          'Dosya seçtiğiniz sürümle değiştirilir; şu anki hali belge '
          'geçmişinde saklanır.',
      canRestore: (entry) => entry.format.toLowerCase() == extension,
    );
    if (entry == null || !mounted) return;
    if (_fileDraft(file).hasChanges) {
      showNotice(
        context,
        'Açık editörde kaydedilmemiş değişiklikler var',
        detail: 'Önce onları kaydedin ya da bırakın.',
        kind: NoticeKind.error,
      );
      return;
    }
    // An editor window of its own holding the document would be left on
    // the text it was given, to be saved back over the version restored.
    if (await DocumentLock.documentHeld(path)) {
      if (mounted) {
        showNotice(
          context,
          'Belge başka bir pencerede düzenleniyor',
          detail: 'Sürüme dönmeden önce o pencereyi kapatın.',
          kind: NoticeKind.error,
        );
      }
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Belge bu sürüme döndürülsün mü?'),
        content: Text(
          '“${file.name}” dosyası ${draftDate(entry.created)} tarihli sürümle '
          'değiştirilecek. Dosyanın şu anki hali belge geçmişinde saklanır; '
          'istediğiniz an ona geri dönebilirsiniz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bu sürüme dön'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await DocumentHistory.instance.restoreToFile(entry, path);
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Sürüme dönülemedi',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      // An editor left open on the old text would write it back on its next
      // save; the next "Düzenle" reads the file again instead.
      _openedEditors.remove(path);
      _viewerRevision[path] = (_viewerRevision[path] ?? 0) + 1;
      final index = _files.indexWhere((f) => f.path == path);
      if (index >= 0) _files[index] = EvrakFile.fromPath(path);
    });
    unawaited(_library.updatePaths([path]));
    showNotice(
      context,
      'Belge seçilen sürüme döndürüldü',
      detail: 'Önceki hali belge geçmişinde saklandı.',
      kind: NoticeKind.success,
    );
  }

  bool _documentActionsOpen = false;
  Future<void> _showDocumentActions(EvrakFile file) async {
    if (_documentActionsOpen) return;
    _documentActionsOpen = true;
    HoverDocumentPreview.dismissActive();
    try {
      final saved = _isEditorMode ? _fileDraft(file).savedPath?.call() : null;
      if (saved != null && await File(saved).exists()) {
        file = EvrakFile.fromPath(saved);
      }
      if (!mounted) return;
      final action = await showDialog<String>(
        context: context,
        useRootNavigator: true,
        builder: (_) => DocumentActionsDialog(file: file),
      );
      if (mounted && action != null) await _previewAction(action, file);
    } finally {
      _documentActionsOpen = false;
    }
  }

  /// A folder sent or shared whole, as a zip with its subfolders.
  Future<void> _shareFolder(String path, {required bool office}) async {
    _closeDrawer();
    showNotice(context, 'Klasör hazırlanıyor…');
    final String zip;
    try {
      zip = await zipFolder(path);
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Klasör hazırlanamadı',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
      return;
    }
    if (!mounted) return;
    if (office) {
      await showSendToOffice(context, [zip]);
    } else {
      await _previewAction('share', EvrakFile.fromPath(zip));
    }
  }

  Future<void> _previewAction(String action, EvrakFile file) async {
    if ([
          'share',
          'saveCopy',
          'external',
          'openWith',
          'sign',
        ].contains(action) &&
        _activeDraft != null) {
      final draft = _activeDraft!;
      if (!await _leaveEditor()) return;
      final path = draft.savedPath?.call();
      if (path != null && await File(path).exists()) {
        file = EvrakFile.fromPath(path);
      }
      if (!mounted) return;
    }
    switch (action) {
      case 'history':
        await _showHistory(file);
      case 'convert':
        _openConvertDialog(specificFiles: [file]);
      case 'sign':
        if (!signingAvailable || file.format != EvrakFormat.udf) return;
        final path = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => SigningDialog(filePath: file.path),
        );
        if (mounted && path != null) await _signed(path);
      case 'optimize':
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => OptimizeDialog(file: file),
        );
      case 'print':
        await _printCurrent();
      case 'newWindow':
        await _openInNewWindow(file);
      case 'external':
        await _fileAction('openDefault', file);
      case 'openWith':
        await _fileAction('openWith', file);
      case 'folder':
        await _fileAction('showFolder', file);
      case 'saveCopy':
        await _saveCopy(file);
      case 'share':
        if (Platform.isAndroid || Platform.isIOS) {
          // A UDF or Word file asks whether it goes as it is or as a PDF.
          await shareAs(context, file.path);
        } else {
          final message = await showDialog<String>(
            context: context,
            builder: (_) => ShareDocumentDialog(path: file.path),
          );
          if (mounted && message != null && message.isNotEmpty) {
            showNotice(context, message, kind: NoticeKind.success);
          }
        }
    }
  }

  Widget _buildWorkspace(BuildContext context, EvrakFile file) {
    final phone = MediaQuery.sizeOf(context).width < 700;
    final scheme = Theme.of(context).colorScheme;
    final pane = _workspace(context, file, phone, scheme);
    if (!phone) return pane;
    // A drag from the left edge goes back, the way a phone expects. Only the
    // edge: a drag anywhere else on the page turns it, or pans a picture
    // that has been zoomed into.
    return Stack(
      children: [
        pane,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 22,
          child: GestureDetector(
            key: const ValueKey('edge-back'),
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              if (details.primaryVelocity != null &&
                  details.primaryVelocity! > 180) {
                unawaited(_back(allowExit: false));
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _workspace(
    BuildContext context,
    EvrakFile file,
    bool phone,
    ColorScheme scheme,
  ) {
    return Column(
      children: [
        // The window's full screen (F11) puts the heading away too.
        if (!_fullScreen && !windowFullScreen.value)
          FoldingChrome(
            // On a phone the heading folds away while the
            // document is scrolled, and returns when it is
            // pulled back.
            enabled: phone,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  key: const ValueKey('preview-header'),
                  height: 56,
                  color: scheme.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Arşive dön',
                        onPressed: _goLibrary,
                        icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Tooltip(
                                message: _shownPath(file),
                                // As wide as the name, so that the ribbon's
                                // tabs follow it.
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    FileBadge(file: file, size: 28),
                                    const SizedBox(width: 10),
                                    Flexible(
                                      child: Text(
                                        p.basename(_shownPath(file)),
                                        key: const ValueKey('workspace-title'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // The editor's ribbon tabs, after the name.
                            if (_isEditorMode &&
                                !phone &&
                                file.format != EvrakFormat.spreadsheet &&
                                !file.format.usesPlainTextEditor) ...[
                              const SizedBox(width: 18),
                              const EditorRibbonTabs(height: 56),
                            ],
                          ],
                        ),
                      ),
                      if (phone && !_isEditorMode)
                        IconButton(
                          tooltip: 'Tam ekran',
                          icon: const Icon(Icons.fullscreen_rounded, size: 22),
                          onPressed: () => _setFullScreen(true),
                        ),
                      if (!phone && file.format.canEdit)
                        OutlinedButton.icon(
                          icon: Icon(
                            _isEditorMode
                                ? Icons.visibility_outlined
                                : Icons.edit_note_rounded,
                            size: 17,
                          ),
                          label: Text(
                            _isEditorMode ? 'Önizlemeye Dön' : 'Düzenle',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () => _toggleEditor(file),
                        ),
                      if (!phone &&
                          !_isEditorMode &&
                          EditorWindow.available &&
                          opensInEditorWindow(file))
                        IconButton(
                          key: const ValueKey('preview-new-window'),
                          tooltip: 'Yeni pencerede düzenle',
                          icon: const Icon(Icons.open_in_new_rounded, size: 19),
                          onPressed: () => unawaited(_openInNewWindow(file)),
                        ),
                      // A phone's heading keeps to the essentials;
                      // printing is in the document's actions.
                      if (!phone &&
                          !_isEditorMode &&
                          speechAvailable &&
                          _readableFormats.contains(file.format))
                        ListenableBuilder(
                          listenable: ReadAloud.instance,
                          builder: (context, _) {
                            final reading =
                                ReadAloud.instance.owner == previewSpeech;
                            return IconButton(
                              key: const ValueKey('preview-read-aloud'),
                              tooltip: reading ? 'Okumayı durdur' : 'Sesli oku',
                              isSelected: reading,
                              icon: const Icon(
                                Icons.record_voice_over_outlined,
                                size: 20,
                              ),
                              onPressed: () => unawaited(_readPreview(file)),
                            );
                          },
                        ),
                      // The lawyer's own AI program, beside the document.
                      if (!phone && !_isEditorMode && AiAssistant.shown)
                        IconButton(
                          key: const ValueKey('preview-ai'),
                          tooltip: 'Yapay zekâ',
                          isSelected: _aiOpen,
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 20,
                          ),
                          onPressed: () => setState(() => _aiOpen = !_aiOpen),
                        ),
                      if (!phone && !_isEditorMode && canPrint(file))
                        IconButton(
                          key: const ValueKey('preview-print'),
                          tooltip: 'Yazdır (Ctrl+P)',
                          icon: const Icon(Icons.print_outlined, size: 20),
                          onPressed: _printCurrent,
                        ),
                      // In the editor its own toolbar has the same button.
                      if (!phone && !_isEditorMode && _hasHistory(file))
                        IconButton(
                          tooltip: 'Belge geçmişi',
                          icon: const Icon(Icons.history_rounded, size: 20),
                          onPressed: () => _showHistory(file),
                        ),
                      if (!phone && _isEditorMode)
                        _editorPanelButton()
                      else if (!phone)
                        IconButton(
                          tooltip: _previewExpanded
                              ? 'Sonuçları göster'
                              : 'Önizlemeyi genişlet',
                          icon: Icon(
                            _previewExpanded
                                ? Icons.fullscreen_exit_rounded
                                : Icons.fullscreen_rounded,
                            size: 21,
                          ),
                          onPressed: () => setState(
                            () => _previewExpanded = !_previewExpanded,
                          ),
                        ),
                      // A phone's two actions, small, where the heading has room.
                      if (phone && file.format.canEdit)
                        TextButton.icon(
                          key: const ValueKey('phone-edit-toggle'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            textStyle: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: () => _toggleEditor(file),
                          icon: Icon(
                            _isEditorMode
                                ? Icons.visibility_outlined
                                : Icons.edit_note_rounded,
                            size: 18,
                          ),
                          label: Text(_isEditorMode ? 'Önizleme' : 'Düzenle'),
                        ),
                      if (phone)
                        IconButton(
                          key: const ValueKey('phone-share'),
                          tooltip: 'Paylaş',
                          icon: const Icon(Icons.ios_share_rounded, size: 20),
                          onPressed: () async {
                            if (_isEditorMode && !await _leaveEditor()) return;
                            final path = _fileDraft(file).savedPath?.call();
                            final target =
                                path != null && await File(path).exists()
                                ? EvrakFile.fromPath(path)
                                : file;
                            if (mounted) await _previewAction('share', target);
                          },
                        ),
                      if (!_isEditorMode)
                        SendToOfficeButton(paths: () => [file.path]),
                      IconButton(
                        tooltip: 'Belge işlemleri',
                        icon: const Icon(Icons.more_horiz_rounded, size: 23),
                        onPressed: () => _showDocumentActions(file),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _documentArea(file, phone)),
              if (_aiOpen && !_isEditorMode && !phone && AiAssistant.shown)
                AiPanel(
                  path: file.path,
                  onClose: () => setState(() => _aiOpen = false),
                  onOpen: (path) => unawaited(_addFiles([path], edit: true)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The document itself: the preview, its open editors and what floats
  /// over them.
  Widget _documentArea(EvrakFile file, bool phone) => ChromeScrollWatcher(
    enabled: phone,
    child: Stack(
      fit: StackFit.expand,
      children: [
        TransitionPane(visible: !_isEditorMode, child: _previewBody(file)),
        if (speechAvailable && !_isEditorMode)
          Positioned(
            left: 0,
            right: 0,
            bottom: 18,
            child: Center(child: SpeechBar(owner: previewSpeech)),
          ),
        // The way back out, floating over the document rather than
        // taking a strip of it. A tap on the page itself belongs to the
        // document — that is how text is selected and highlighted.
        if (_fullScreen)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 6,
            right: 8,
            child: Material(
              color: Colors.black.withValues(alpha: .55),
              shape: const CircleBorder(),
              child: IconButton(
                key: const ValueKey('preview-exit-fullscreen'),
                tooltip: 'Tam ekrandan çık',
                icon: const Icon(
                  Icons.fullscreen_exit_rounded,
                  size: 22,
                  color: Colors.white,
                ),
                onPressed: () => _setFullScreen(false),
              ),
            ),
          ),
        for (final opened in _files.where(
          (f) => _openedEditors.contains(f.path),
        ))
          TransitionPane(
            key: ValueKey(
              'draft_${opened.path}_${_editorGenerations[opened.path] ?? 0}',
            ),
            visible: _isEditorMode && opened.path == file.path,
            child: TickerMode(
              enabled:
                  !_showLibrary &&
                  !_isNewDocument &&
                  _isEditorMode &&
                  opened.path == file.path,
              child: opened.format == EvrakFormat.spreadsheet
                  ? SpreadsheetEditor(
                      path: opened.path,
                      draft: _fileDraft(opened),
                      onSaved: _saved,
                    )
                  : opened.format.usesPlainTextEditor
                  ? PlainTextEditor(
                      path: opened.path,
                      draft: _fileDraft(opened),
                      onSaved: _saved,
                    )
                  : EditorWidget(
                      hostTabs: MediaQuery.sizeOf(context).width >= 700,
                      fileHost: _editorFileHost,
                      draft: _fileDraft(opened),
                      library: _library,
                      onSaved: _saved,
                      onSigned: _signed,
                      initialFilePath: opened.path,
                      initialFormat: opened.format,
                      initialPdfTextLoader: opened.format == EvrakFormat.pdf
                          ? () => _loadViewerPdfText(opened.path)
                          : null,
                      reveal: _revealAt[opened.path],
                      liveAsk: _liveAsk[opened.path] ?? 0,
                      isActive:
                          !_showLibrary &&
                          !_isNewDocument &&
                          _isEditorMode &&
                          opened.path == file.path,
                    ),
            ),
          ),
      ],
    ),
  );

  static const _readableFormats = {
    EvrakFormat.pdf,
    EvrakFormat.udf,
    EvrakFormat.docx,
    EvrakFormat.odt,
    EvrakFormat.rtf,
    EvrakFormat.doc,
    EvrakFormat.html,
    EvrakFormat.markdown,
    EvrakFormat.text,
  };

  void _stopPreviewSpeech() {
    if (ReadAloud.instance.owner == previewSpeech) {
      unawaited(ReadAloud.instance.stop());
    }
  }

  /// Reads the document being previewed aloud from the top; pressed again,
  /// stops.
  Future<void> _readPreview(EvrakFile file) async {
    final reading = ReadAloud.instance;
    if (reading.state != ReadState.idle && reading.owner == previewSpeech) {
      await reading.stop();
      return;
    }
    await readAloud(
      context,
      owner: previewSpeech,
      text: () async {
        final model = await ConverterService.extractDocModel(
          await File(file.path).readAsBytes(),
          file.format,
        );
        return [for (final block in model?.blocks ?? const []) block.plainText]
            .join('\n');
      },
      emptyDetail: file.format == EvrakFormat.pdf
          ? 'Taranmış bir PDF olabilir; önce metin tanıma gerekir.'
          : null,
    );
  }

  /// [file] in an editor window of its own, beside this one. What is open
  /// in this window's editor stays here: the new window then only reads it,
  /// and says why.
  Future<void> _openInNewWindow(EvrakFile file) async {
    // An editor kept here from before, not being written in and with
    // nothing unsaved, lets go of the document: it held its claim, and the
    // new window opened it only to read.
    final path = file.path;
    final editing = _isEditorMode && _selectedFile?.path == path;
    if (_openedEditors.contains(path) &&
        !editing &&
        !_fileDraft(file).hasChanges) {
      setState(() => _openedEditors.remove(path));
      await WidgetsBinding.instance.endOfFrame;
      for (var i = 0; i < 100 && DocumentLock.holdsDocument(path); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!mounted) return;
    }
    try {
      await EditorWindow.open(file.path);
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Yeni pencere açılamadı',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
    }
  }

  Future<void> _printCurrent() async {
    final file = _selectedFile;
    if (file == null) return;

    try {
      Uint8List? pdf;
      if (file.format == EvrakFormat.pdf) {
        pdf = await File(file.path).readAsBytes();
      } else if (file.format == EvrakFormat.tif) {
        pdf = await TiffService.tiffToPdf(await File(file.path).readAsBytes());
      } else {
        final model = await ConverterService.extractDocModel(
          await File(file.path).readAsBytes(),
          file.format,
        );
        if (model != null) {
          pdf = await PdfService.modelToPdfBytes(model, title: file.baseName);
        }
      }
      if (pdf != null && mounted) {
        await PrintScreen.show(context, pdf: pdf, name: file.name);
      }
    } catch (e) {
      if (mounted) {
        showNotice(
          context,
          'Yazdırılamadı',
          detail: '$e',
          kind: NoticeKind.error,
        );
      }
    }
  }

  Future<void> _fileAction(String action, EvrakFile file) async {
    try {
      await FileActions.invoke(action, file.path);
    } catch (e) {
      if (mounted) {
        final message = e is PlatformException
            ? e.message ?? 'İşlem tamamlanamadı.'
            : '$e';
        showNotice(context, message, kind: NoticeKind.error);
      }
    }
  }

  /// A crop has been written beside the original.
  ///
  /// The folder is watched, so the new photograph arrives in the gallery
  /// on its own. What the reader needs is to be told it happened, and a
  /// way straight to it, since a crop is usually made to be used.
  void _cropSaved(String path) {
    if (!mounted) return;
    final name = path.split(Platform.pathSeparator).last;
    showNotice(
      context,
      '$name kaydedildi.',
      kind: NoticeKind.success,
      actionLabel: 'Aç',
      onAction: () => _selectFile(EvrakFile.fromPath(path)),
      duration: const Duration(seconds: 6),
    );
  }

  /// The viewer, with the crossing from one picture to the next.
  ///
  /// A photograph is faded across: stepping through a folder with a hard
  /// cut on every press reads as flicker rather than as movement, and two
  /// pictures are cheap to hold for a sixth of a second. A document is
  /// swapped outright, because two PDF viewers alive at once are not.
  Widget _previewBody(EvrakFile file) {
    final keyed = KeyedSubtree(
      key: ValueKey('preview_${file.path}_${_viewerRevision[file.path] ?? 0}'),
      child: _buildFileViewer(file),
    );
    if (file.format != EvrakFormat.image && file.format != EvrakFormat.svg) {
      return keyed;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      // Stacked rather than laid side by side, so the one arriving is
      // already where it belongs while the one leaving fades off it.
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [...previous, ?current],
      ),
      child: keyed,
    );
  }

  Widget _buildFileViewer(EvrakFile file) {
    switch (file.format) {
      case EvrakFormat.spreadsheet:
        return SpreadsheetViewer(path: file.path);
      case EvrakFormat.pdf:
        return PdfViewerWidget(
          key: ValueKey('pdf_${file.path}'),
          filePath: file.path,
          library: _library,
          onPastEnd: _stepFile,
          chrome: !_fullScreen,
          initialPage: _readingPage[file.path],
          onPageChanged: (page) => _readingPage[file.path] = page,
          onTextLoaderChanged: (loader) {
            if (loader == null) {
              _pdfTextLoaders.remove(file.path);
            } else {
              _pdfTextLoaders[file.path] = loader;
            }
          },
        );

      case EvrakFormat.tif:
        return TiffViewerWidget(
          key: ValueKey('tif_${file.path}'),
          filePath: file.path,
          library: _library,
          onConvertToPdfRequested: () =>
              _openConvertDialog(specificFiles: [file]),
          initialPage: _readingPage[file.path],
          onPageChanged: (page) => _readingPage[file.path] = page,
        );

      case EvrakFormat.svg:
      case EvrakFormat.image:
        {
          final at = _library.hits.indexWhere(
            (hit) => hit.file.path == file.path,
          );
          return ImageViewerWidget(
            key: ValueKey(file.path),
            filePath: file.path,
            library: _library,
            onPastEnd: _stepFile,
            chrome: !_fullScreen,
            // Counted against the whole folder, not against what has been
            // loaded so far: a reader wants to know they are third of six
            // hundred, not third of the fifty fetched.
            position: at >= 0 ? at + 1 : null,
            total: at >= 0 ? _library.matches : null,
            onFullScreen: () => _setFullScreen(!_fullScreen),
            onCropped: _cropSaved,
            // From the gallery the picture is the whole of what was asked
            // for, so it takes the keyboard without waiting to be clicked.
            grabFocus: _group == 'images',
          );
        }

      case EvrakFormat.odt:
      case EvrakFormat.rtf:
      case EvrakFormat.doc:
      case EvrakFormat.html:
      case EvrakFormat.markdown:
      case EvrakFormat.udf:
      case EvrakFormat.docx:
      case EvrakFormat.text:
        return DocumentPreviewWidget(
          key: ValueKey('view_${file.path}'),
          file: file,
          onPastEnd: _stepFile,
          chrome: !_fullScreen,
          onEditAt: _editsOnDoubleClick(file)
              ? (anchor) => _editAt(file, anchor)
              : null,
        );

      case EvrakFormat.data:
        return DataPreviewWidget(key: ValueKey(file.path), filePath: file.path);
      default:
        return const Center(
          child: Text('Bu format için önizleme desteklenmiyor.'),
        );
    }
  }
}

/// The phone's heading: one line, and "Folio" alone where large type leaves
/// no room for the whole name, which a screen reader still reads. Wrapped,
/// its second line ran under the bar's edge and was lost.
class _PhoneTitle extends StatelessWidget {
  const _PhoneTitle();

  static const _style = TextStyle(fontWeight: FontWeight.w700, fontSize: 17);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const full = 'LifeOS Folio';
      final painter = TextPainter(
        // Measured in the face it is drawn in.
        text: TextSpan(
          text: full,
          style: DefaultTextStyle.of(context).style.merge(_style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= box.maxWidth;
      painter.dispose();
      return Semantics(
        label: full,
        excludeSemantics: true,
        child: Text(
          fits ? full : 'Folio',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: _style,
        ),
      );
    },
  );
}

/// A hinge that hides part of the window, or a fold held half open like a
/// book, running from top to bottom: the part of the window it takes, in
/// the window's coordinates. Null when there is none, or the fold lies flat
/// (an unfolded Fold): text and buttons can cross a flat fold.
@visibleForTesting
Rect? separatingHinge(MediaQueryData media) {
  for (final feature in media.displayFeatures) {
    if (feature.type == DisplayFeatureType.cutout) continue;
    final bounds = feature.bounds;
    final upright =
        bounds.height >= media.size.height * .9 &&
        bounds.width < media.size.width / 4;
    final separating =
        bounds.width > 0 ||
        feature.state == DisplayFeatureState.postureHalfOpened;
    if (upright &&
        separating &&
        bounds.left > 0 &&
        bounds.right < media.size.width) {
      return bounds;
    }
  }
  return null;
}
