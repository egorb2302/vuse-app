import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/account.dart';
import '../data/app_update.dart';
import '../data/auto_backup.dart';
import '../data/backup.dart';
import '../data/backup_source.dart';
import '../data/links.dart';
import '../data/reminders.dart';
import '../data/session_store.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';
import 'restore_screen.dart';
import 'sign_in_button.dart';

const defaultApiBase = String.fromEnvironment('VUSE_API_BASE');
const appVersion = '0.14.0';
const defaultReminderMinutes = 18 * 60;

typedef _Copy = String Function(AppLocalizations l10n);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    this.backupSource = const DeviceBackupSource(),
    this.autoBackup,
    this.canShowHistory = false,
    this.googleClient = googleClientId,
    this.identity = const DeviceGoogleIdentity(),
    this.exchange = exchangeGoogleToken,
    this.healthFetch = fetchHealth,
    this.links = const DeviceLinks(),
    this.reminders = const DeviceReminders(),
  });
  final Reminders reminders;
  final SessionRepository store;
  final BackupSource backupSource;
  final AutoBackup? autoBackup;
  final bool canShowHistory;
  final String googleClient;
  final GoogleIdentity identity;
  final SessionExchange exchange;
  final HealthFetch healthFetch;
  final Links links;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController();
  String _savedUrl = '';
  final _token = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _restoring = false;
  _Copy? _message;
  bool _error = false;
  final _backupNotice = GlobalKey();
  _Copy? _backupMessage;
  bool _backupError = false;
  bool _restored = false;
  _Copy? _languageMessage;
  bool _autoBusy = false;
  _Copy? _autoMessage;
  bool _autoError = false;
  Account? _account;
  int _sessionCount = 0;
  String _savedCode = '';
  bool _signingIn = false;
  final _accountNotice = GlobalKey();
  _Copy? _accountMessage;
  bool _accountError = false;
  AppUpdate? _update;
  bool _remindersOn = false;
  bool _remindersBlocked = false;
  bool _remindersBusy = false;
  int _reminderMinutes = defaultReminderMinutes;

  final _tick = ValueNotifier<int>(0);
  String? _themeMessage;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _tick.value++;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final url = await widget.store.setting('apiBase');
      final token = await widget.store.setting('gatewayToken');
      final account = await savedAccount(widget.store);
      var count = 0;
      try {
        count = (await widget.store.all()).length;
      } catch (_) {}
      final stored = await widget.store.setting(reminderTimeSetting);
      final reminder = parseReminderTime(stored);
      final remembered = parseReminderTime(stored?.replaceFirst('-', ''));
      var blocked = false;
      if (reminder != null) {
        try {
          blocked = !await widget.reminders.permitted();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _remindersOn = reminder != null;
        _remindersBlocked = blocked;
        _reminderMinutes = remembered ?? defaultReminderMinutes;
        _sessionCount = count;
        _url.text = url ?? defaultApiBase;
        _savedUrl = _url.text.trim();
        _token.text = token ?? '';
        _savedCode = token ?? '';
        _account = account;
        _loading = false;
      });
      _checkUpdate(url ?? defaultApiBase);
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = (l10n) => l10n.connectionLoadFailed;
          _error = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _checkUpdate(String base) async {
    try {
      final body = await widget.healthFetch(base);
      if (body == null) return;
      final update = parseAppUpdate(body, appVersion);
      if (update != null && mounted) setState(() => _update = update);
    } catch (_) {}
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    _tick.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.store.saveSetting('apiBase', _url.text.trim());
      await widget.store.saveSetting('gatewayToken', _token.text.trim());
      if (mounted) {
        setState(() {
          _savedCode = _token.text.trim();
          _savedUrl = _url.text.trim();
          _message = (l10n) => l10n.connectionSaved;
          _error = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = (l10n) => l10n.connectionSaveFailed;
          _error = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseLanguage() async {
    final current = context.languageCode;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          for (final entry in appLanguages.entries)
            ListTile(
              title: Text(entry.value),
              selected: entry.key == current,
              trailing: entry.key == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, entry.key),
            ),
        ],
      ),
    );
    if (chosen == null || chosen == current || !mounted) return;
    final language = LanguageScope.maybeOf(context);
    setState(() => _languageMessage = null);
    try {
      await widget.store.saveSetting(languageSetting, chosen);
      language?.value = Locale(chosen);
    } catch (_) {
      if (mounted) {
        setState(() => _languageMessage = (l10n) => l10n.languageSaveFailed);
      }
    }
  }

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _backupMessage = null;
      _restored = false;
    });
    try {
      final json = await widget.store.export();
      if (!mounted) return;
      final title = context.l10n.exportShareTitle;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          title: title,
          files: [
            XFile.fromData(utf8.encode(json), mimeType: 'application/json'),
          ],
          fileNameOverrides: ['vuse-export.json'],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      _showBackupMessage((l10n) => l10n.exportFailed, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showBackupMessage(
    _Copy text, {
    required bool error,
    bool restored = false,
  }) {
    if (!mounted) return;
    setState(() {
      _backupMessage = text;
      _backupError = error;
      _restored = restored;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notice = _backupNotice.currentContext;
      if (notice != null && notice.mounted) {
        Scrollable.ensureVisible(
          notice,
          duration: const Duration(milliseconds: 200),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _restoring = true;
      _backupMessage = null;
      _restored = false;
    });
    try {
      final backup = await widget.backupSource.choose();
      if (backup == null || !mounted) return;
      final preview = await widget.store.planRestore(backup.sessions);
      if (!mounted) return;
      setState(() => _restoring = false);
      final report = await Navigator.push<RestoreReport>(
        context,
        MaterialPageRoute(
          builder: (_) => RestoreScreen(
            store: widget.store,
            backup: backup,
            preview: preview,
          ),
        ),
      );
      if (report == null) return;
      try {
        final count = (await widget.store.all()).length;
        if (mounted) setState(() => _sessionCount = count);
      } catch (_) {}
      _showBackupMessage(
        (l10n) => _restoredText(l10n, report),
        error: false,
        restored: report.added.isNotEmpty,
      );
    } on BackupException catch (problem) {
      _showBackupMessage(
        (l10n) => backupMessage(l10n, problem.problem),
        error: true,
      );
    } catch (_) {
      _showBackupMessage((l10n) => l10n.restoreCompareFailed, error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _restoring = false;
        });
      }
    }
  }

  Future<void> _signIn() async {
    if (_signingIn || _busy) return;
    setState(() {
      _signingIn = true;
      _accountMessage = null;
    });
    _Copy? message;
    var error = true;
    Account? account;
    try {
      final base = await widget.store.setting('apiBase') ?? defaultApiBase;
      account = await signInWithGoogle(
        store: widget.store,
        baseUrl: base,
        clientId: widget.googleClient,
        identity: widget.identity,
        exchange: widget.exchange,
      );
      if (account != null) {
        error = false;
        message = (l10n) => l10n.accountSignedIn(account!.label);
      }
    } on SignInException catch (problem) {
      message = (l10n) => signInMessage(l10n, problem.problem);
    } catch (_) {
      message = (l10n) => l10n.accountFailed;
    }
    if (!mounted) return;
    setState(() {
      _signingIn = false;
      if (account != null) _account = account;
      _accountMessage = message;
      _accountError = error;
    });
    _revealAccountNotice();
  }

  void _revealAccountNotice() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notice = _accountNotice.currentContext;
      if (notice != null && notice.mounted) {
        Scrollable.ensureVisible(
          notice,
          duration: const Duration(milliseconds: 200),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Future<void> _signOut() async {
    if (_signingIn || _busy) return;
    setState(() {
      _signingIn = true;
      _accountMessage = null;
    });
    _Copy message = (l10n) => l10n.accountSignedOut;
    var error = false;
    try {
      await signOutOfGoogle(widget.store, identity: widget.identity);
    } catch (_) {
      message = (l10n) => l10n.accountFailed;
      error = true;
    }
    if (!mounted) return;
    setState(() {
      _signingIn = false;
      if (!error) _account = null;
      _accountMessage = message;
      _accountError = error;
    });
    _revealAccountNotice();
  }

  Widget _updateSection(BuildContext context, AppUpdate update) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: _live(
        Container(
          key: const Key('update-notice'),
          width: double.infinity,
          padding: const EdgeInsets.all(VuseSpace.containerPadding),
          decoration: BoxDecoration(
            color: VuseColors.primaryContainer,
            borderRadius: BorderRadius.circular(VuseRadius.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.updateTitle,
                  style: Theme.of(context).textTheme.titleMedium!
                      .copyWith(color: VuseColors.onPrimaryContainer),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.updateBody(update.version),
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: VuseColors.onPrimaryContainer),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('update-download'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  backgroundColor: VuseColors.primary,
                  foregroundColor: VuseColors.onPrimary,
                ),
                onPressed: () => widget.links.open(update.url),
                icon: const Icon(Icons.download),
                label: Text(l10n.updateDownload),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: SectionTitle(text),
  );

  Widget _footer(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
    child: Text(
      text,
      style: VuseType.meta.copyWith(
        fontSize: 13.5,
        height: 1.45,
        color: VuseColors.onSurfaceVariant,
      ),
    ),
  );

  Widget _lead(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium!
          .copyWith(color: VuseColors.onSurfaceVariant),
    ),
  );

  Icon get _chevron =>
      Icon(Icons.chevron_right, color: VuseColors.onSurfaceVariant);

  static const _spinner = SizedBox.square(
    dimension: 24,
    child: Padding(
      padding: EdgeInsets.all(3),
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );

  Widget _live(Widget child) =>
      Semantics(liveRegion: true, container: true, child: child);

  Widget _signInButton(AppLocalizations l10n, bool busy) => GoogleSignInButton(
    key: const Key('account-sign-in'),
    signingIn: _signingIn,
    onPressed: busy ? null : _signIn,
  );

  Widget _signedInCard(AppLocalizations l10n, Account account, bool busy) {
    final label = account.label;
    final initial = label.isEmpty ? '?' : label.characters.first.toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: VuseColors.primaryContainer,
                child: Text(
                  initial,
                  style: TextStyle(
                    fontFamily: VuseType.sans,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: VuseColors.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: VuseType.sans,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: VuseColors.onSurface,
                      ),
                    ),
                    if (account.name.isNotEmpty && account.email.isNotEmpty)
                      Text(
                        account.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VuseType.meta.copyWith(
                          fontSize: 13.5,
                          color: VuseColors.onSurfaceVariant,
                        ),
                      ),
                    Text(
                      l10n.designSettingsSignedIn,
                      style: VuseType.meta.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: VuseColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('account-sign-out'),
          onPressed: busy ? null : _signOut,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
            side: BorderSide(color: VuseColors.outline),
            foregroundColor: VuseColors.onSurface,
          ),
          icon: _signingIn ? _spinner : const Icon(Icons.logout),
          label: Text(l10n.accountSignOut),
        ),
      ],
    );
  }

  Widget _accountSection(BuildContext context) {
    final l10n = context.l10n;
    final account = _account;
    final busy = _busy || _signingIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(VuseSpace.containerPadding),
          decoration: BoxDecoration(
            color: VuseColors.surfaceContainer,
            borderRadius: BorderRadius.circular(VuseRadius.card),
          ),
          child: account == null
              ? _signInButton(l10n, busy)
              : _signedInCard(l10n, account, busy),
        ),
        if (account != null && _savedCode.isNotEmpty)
          _footer(l10n.accountCodeFirst),
        _footer(l10n.accountBody),
        if (_accountMessage != null) ...[
          const SizedBox(height: 12),
          _live(
            Notice(
              key: _accountNotice,
              _accountMessage!(l10n),
              error: _accountError,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _autoAction(
    Future<(_Copy, bool)?> Function(AutoBackup backup) run,
  ) async {
    final backup = widget.autoBackup;
    if (backup == null || _autoBusy) return;
    setState(() {
      _autoBusy = true;
      _autoMessage = null;
    });
    (_Copy, bool)? message;
    try {
      message = await run(backup);
    } catch (_) {
      message = ((l10n) => l10n.autoBackupSettingsFailed, true);
    }
    if (!mounted) return;
    setState(() {
      _autoBusy = false;
      _autoMessage = message?.$1;
      _autoError = message?.$2 ?? false;
    });
  }

  Future<void> _chooseBackupFile() => _autoAction((backup) async {
    final problem = await backup.choose();
    return problem == null
        ? null
        : ((AppLocalizations l10n) => autoBackupMessage(l10n, problem), true);
  });

  Future<void> _backUpNow() => _autoAction((backup) async {
    await backup.backUpNow();
    return null;
  });

  Future<void> _turnOffBackup() => _autoAction((backup) async {
    await backup.turnOff();
    return ((AppLocalizations l10n) => l10n.autoBackupOff, false);
  });

  Widget _autoBackupSection(BuildContext context, AutoBackup backup) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final location = backup.location;
    final problem = backup.problem;
    final busy = _busy || _autoBusy;
    final saved = backup.savedAt;
    final status = backup.writing
        ? l10n.autoBackupSaving
        : saved == null
        ? l10n.autoBackupNotSaved
        : l10n.autoBackupSaved(shortDateTime(context, saved));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l10n.autoBackupSection),
        VuseListGroup(
          children: [
            if (location == null)
              VuseListRow(
                key: const Key('auto-backup-on'),
                tappable: true,
                onTap: busy ? null : _chooseBackupFile,
                icon: Icons.cloud_upload_outlined,
                title: l10n.autoBackupTurnOn,
                status: l10n.designSettingsOff,
              )
            else ...[
              _live(
                VuseListRow(
                  leading: problem == null
                      ? null
                      : Icon(Icons.error_outline, color: colors.error),
                  icon: Icons.cloud_done_outlined,
                  title: location.name.isEmpty
                      ? autoBackupFileName
                      : location.name,
                  subtitle: location.place.isEmpty
                      ? status
                      : '${location.place} · $status',
                  status: problem == null
                      ? l10n.designSettingsOn
                      : l10n.designSettingsStopped,
                  statusColor: problem == null
                      ? VuseColors.primary
                      : colors.error,
                ),
              ),
              VuseListRow(
                key: const Key('auto-backup-now'),
                tappable: true,
                onTap: busy || backup.writing ? null : _backUpNow,
                icon: Icons.backup_outlined,
                leading: backup.writing ? _spinner : null,
                title: l10n.autoBackupNow,
              ),
              VuseListRow(
                key: const Key('auto-backup-change'),
                tappable: true,
                onTap: busy ? null : _chooseBackupFile,
                icon: Icons.drive_file_move_outline,
                title: l10n.autoBackupChange,
              ),
              VuseListRow(
                key: const Key('auto-backup-off'),
                tappable: true,
                onTap: busy ? null : _turnOffBackup,
                icon: Icons.cloud_off_outlined,
                title: l10n.autoBackupTurnOff,
              ),
            ],
          ],
        ),
        if (problem != null && location != null) ...[
          const SizedBox(height: 12),
          _live(Notice(autoBackupMessage(l10n, problem), error: true)),
        ],
        if (_autoMessage != null) ...[
          const SizedBox(height: 12),
          _live(Notice(_autoMessage!(l10n), error: _autoError)),
        ],
        _footer(l10n.autoBackupBody),
      ],
    );
  }

  Widget _dataSection(BuildContext context) {
    final l10n = context.l10n;
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      shape: const StadiumBorder(),
      side: BorderSide(color: VuseColors.outline),
      foregroundColor: VuseColors.primary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l10n.designSettingsYourData),
        OutlinedButton.icon(
          style: style,
          onPressed: _busy ? null : _export,
          icon: const Icon(Icons.ios_share),
          label: Text(l10n.exportAction),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: style,
          onPressed: _busy ? null : _restore,
          icon: _restoring
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.settings_backup_restore),
          label: Text(_restoring ? l10n.restoreReading : l10n.restoreAction),
        ),
        if (_backupMessage != null) ...[
          const SizedBox(height: 12),
          Notice(
            key: _backupNotice,
            _backupMessage!(l10n),
            error: _backupError,
            action: _restored && widget.canShowHistory
                ? TextButton(
                    onPressed: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.pop(true);
                    },
                    child: Text(l10n.showInHistory),
                  )
                : null,
          ),
        ],
        _footer(l10n.settingsStorageBody),
        _footer(l10n.settingsRestoreBody),
      ],
    );
  }

  Future<void> _deleteAll() async {
    final l10n = context.l10n;
    final count = _sessionCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.settingsDeleteAllTitle),
        content: Text(l10n.settingsDeleteAllBody(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.settingsDeleteEverything),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await widget.store.deleteAll();
      if (mounted) setState(() => _sessionCount = 0);
      messenger.showSnackBar(SnackBar(content: Text(l10n.settingsDeletedAll)));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.libraryDeleteFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _eraseSection(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l10n.settingsEraseSection),
        VuseListGroup(
          children: [
            VuseListRow(
              key: const Key('delete-all'),
              tappable: true,
              onTap: _busy || _sessionCount == 0 ? null : _deleteAll,
              icon: Icons.delete_outline,
              title: l10n.settingsDeleteAll,
            ),
          ],
        ),
      ],
    );
  }

  Widget _connectionSection(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _lead(l10n.aiBody),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
          child: Semantics(
            header: true,
            child: Text(
              l10n.designSettingsAdvanced,
              style: Theme.of(context).textTheme.titleSmall!
                  .copyWith(color: VuseColors.onSurface),
            ),
          ),
        ),
        TextFormField(
          controller: _url,
          autocorrect: false,
          keyboardType: TextInputType.url,
          style: vuseFieldText,
          decoration: vuseFieldDecoration(
            context,
            label: l10n.serviceUrlLabel,
            hint: 'https://your-service.workers.dev',
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) return null;
            final uri = Uri.tryParse(value.trim());
            final local =
                uri != null &&
                ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host);
            if (uri == null ||
                !uri.hasAuthority ||
                uri.userInfo.isNotEmpty ||
                uri.hasQuery ||
                uri.hasFragment ||
                (uri.scheme != 'https' && !(uri.scheme == 'http' && local)) ||
                (uri.path.isNotEmpty && uri.path != '/')) {
              return l10n.serviceUrlInvalid;
            }
            return null;
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _token,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          style: vuseFieldText,
          decoration: vuseFieldDecoration(
            context,
            label: l10n.accessCodeLabel,
            helper: l10n.accessCodeHelper,
          ),
          maxLength: 256,
        ),
        const SizedBox(height: 12),
        LButton(
          label: l10n.saveConnection,
          height: 56,
          onPressed: _busy || _signingIn ? null : _save,
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          _live(Notice(_message!(l10n), error: _error)),
        ],
      ],
    );
  }

  Future<void> _setReminders(bool on) async {
    if (_remindersBusy) return;
    setState(() => _remindersBusy = true);
    var granted = true;
    var saved = true;
    try {
      if (on) {
        granted =
            await widget.reminders.requestPermission() ||
            await widget.reminders.permitted();
      }
      if (!on || granted) {
        await widget.store.saveSetting(
          reminderTimeSetting,
          '${on ? '' : '-'}${formatReminderTime(_reminderMinutes)}',
        );
      }
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    setState(() {
      _remindersBusy = false;
      if (saved) _remindersOn = on && granted;
      _remindersBlocked = on && !granted;
    });
  }

  Future<void> _pickReminderTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _reminderMinutes ~/ 60,
        minute: _reminderMinutes % 60,
      ),
    );
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    try {
      await widget.store.saveSetting(
        reminderTimeSetting,
        formatReminderTime(minutes),
      );
    } catch (_) {
      return;
    }
    if (mounted) setState(() => _reminderMinutes = minutes);
  }

  Widget _remindersSection(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        VuseListGroup(
          children: [
            SwitchListTile(
              key: const Key('reminders-switch'),
              value: _remindersOn,
              onChanged: _remindersBusy ? null : _setReminders,
              title: Text(l10n.remindersSwitch),
              secondary: Icon(
                Icons.notifications_none,
                color: VuseColors.primary,
              ),
              contentPadding: const EdgeInsetsDirectional.fromSTEB(
                16,
                4,
                16,
                4,
              ),
            ),
            if (_remindersOn)
              VuseListRow(
                key: const Key('reminders-time'),
                tappable: true,
                onTap: _pickReminderTime,
                icon: Icons.schedule,
                title: l10n.remindersTime(formatReminderTime(_reminderMinutes)),
                trailing: _chevron,
              ),
          ],
        ),
        if (_remindersBlocked) ...[
          const SizedBox(height: 12),
          _live(
            Notice(
              l10n.remindersBlocked,
              error: true,
              action: TextButton(
                key: const Key('reminders-open-settings'),
                onPressed: () => widget.reminders.openSettings(),
                child: Text(l10n.remindersOpenSettings),
              ),
            ),
          ),
        ],
        _footer(l10n.remindersBody),
      ],
    );
  }

  Widget _languageSection(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l10n.languageSection),
        VuseListGroup(
          children: [
            VuseListRow(
              tappable: true,
              onTap: _busy ? null : _chooseLanguage,
              icon: Icons.translate,
              title: appLanguages[context.languageCode] ?? appLanguages['en']!,
              trailing: _chevron,
            ),
          ],
        ),
        if (_languageMessage != null) ...[
          const SizedBox(height: 12),
          _live(Notice(_languageMessage!(l10n), error: true)),
        ],
        _footer(l10n.languageBody),
      ],
    );
  }

  Widget _aboutSection(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _lead(l10n.aboutBody),
        VuseListGroup(
          children: [
            VuseListRow(
              icon: Icons.info_outline,
              title: l10n.versionLabel(appVersion),
            ),
          ],
        ),
      ],
    );
  }

  String _restoredText(AppLocalizations l10n, RestoreReport report) => [
    if (report.added.isNotEmpty || report.topicsAdded == 0)
      l10n.restoredAdded(report.added.length),
    if (report.topicsAdded > 0) l10n.restoredTopics(report.topicsAdded),
    if (report.identical.isNotEmpty)
      l10n.restoredIdentical(report.identical.length),
    if (report.conflicts.isNotEmpty)
      l10n.restoredConflicts(report.conflicts.length),
  ].join(' ');

  Future<void> _chooseTheme(ThemeMode mode) async {
    final scope = ThemeModeScope.maybeOf(context);
    if (scope == null || scope.value == mode) return;
    setState(() => _themeMessage = null);
    try {
      await widget.store.saveSetting(themeSetting, themeModeValue(mode));
      scope.value = mode;
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(() => _themeMessage = context.l10n.themeSaveFailed);
      }
    }
  }

  String _themeName(AppLocalizations l10n, ThemeMode mode) => switch (mode) {
    ThemeMode.system => l10n.themeSystem,
    ThemeMode.light => l10n.themeLight,
    ThemeMode.dark => l10n.themeDark,
  };

  Widget _themeSection(BuildContext context) {
    final l10n = context.l10n;
    final scope = ThemeModeScope.maybeOf(this.context);
    final current = scope?.value ?? ThemeMode.system;
    const icons = {
      ThemeMode.system: Icons.brightness_auto_outlined,
      ThemeMode.light: Icons.light_mode_outlined,
      ThemeMode.dark: Icons.dark_mode_outlined,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l10n.themeSection),
        VuseListGroup(
          children: [
            for (final mode in ThemeMode.values)
              Semantics(
                selected: mode == current,
                inMutuallyExclusiveGroup: true,
                child: VuseListRow(
                  key: Key('theme-${mode.name}'),
                  tappable: true,
                  onTap: scope == null ? null : () => _chooseTheme(mode),
                  icon: icons[mode],
                  title: _themeName(l10n, mode),
                  trailing: mode == current
                      ? Icon(Icons.check, color: VuseColors.primary)
                      : null,
                ),
              ),
          ],
        ),
        if (_themeMessage != null) ...[
          const SizedBox(height: 12),
          _live(Notice(_themeMessage!, error: true)),
        ],
        _footer(l10n.themeBody),
      ],
    );
  }

  List<Widget> _appearancePage(BuildContext context) => [
    _themeSection(context),
    _languageSection(context),
  ];

  List<Widget> _backupPage(BuildContext context) => [
    if (widget.autoBackup case final backup?)
      ListenableBuilder(
        listenable: backup,
        builder: (context, _) => _autoBackupSection(context, backup),
      ),
    _dataSection(context),
    _eraseSection(context),
  ];

  List<Widget> _aiPage(BuildContext context) => [
    Form(key: _form, child: _connectionSection(context)),
  ];

  List<Widget> _aboutPage(BuildContext context) => [_aboutSection(context)];

  List<Widget> _remindersPage(BuildContext context) => [
    _remindersSection(context),
  ];

  void _open(_Copy title, List<Widget> Function(BuildContext) build) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _SectionPage(title: title, listenable: _tick, pageBuilder: build),
      ),
    );
  }

  Widget _sectionRow({
    required Key key,
    required IconData icon,
    required String title,
    required String summary,
    required VoidCallback onTap,
  }) => VuseListRow(
    key: key,
    tappable: true,
    onTap: onTap,
    icon: icon,
    title: title,
    subtitle: summary,
    trailing: _chevron,
  );

  String _aiSummary(AppLocalizations l10n) {
    final text = _savedUrl;
    final host = Uri.tryParse(text)?.host ?? '';
    if (host.isNotEmpty) return host;
    return text.isEmpty ? l10n.settingsAiNotSet : text;
  }

  String _backupSummary(AppLocalizations l10n) {
    final backup = widget.autoBackup;
    if (backup == null) return l10n.settingsBackupSummaryLocal;
    if (backup.location == null) return l10n.settingsBackupSummaryOff;
    return backup.problem == null
        ? l10n.settingsBackupSummaryOn
        : l10n.designSettingsStopped;
  }

  Widget _sectionRows(BuildContext context) {
    final l10n = context.l10n;
    final theme =
        ThemeModeScope.maybeOf(this.context)?.value ?? ThemeMode.system;
    final language = appLanguages[context.languageCode] ?? appLanguages['en']!;
    Widget backupRow() => _sectionRow(
      key: const Key('section-backup'),
      icon: Icons.cloud_upload_outlined,
      title: l10n.settingsBackupSection,
      summary: _backupSummary(l10n),
      onTap: () => _open((l) => l.settingsBackupSection, _backupPage),
    );
    return VuseListGroup(
      children: [
        _sectionRow(
          key: const Key('section-appearance'),
          icon: Icons.palette_outlined,
          title: l10n.appearanceSection,
          summary: '${_themeName(l10n, theme)} · $language',
          onTap: () => _open((l) => l.appearanceSection, _appearancePage),
        ),
        _sectionRow(
          key: const Key('section-reminders'),
          icon: Icons.notifications_none,
          title: l10n.remindersSection,
          summary: _remindersOn
              ? l10n.remindersTime(formatReminderTime(_reminderMinutes))
              : l10n.designSettingsOff,
          onTap: () => _open((l) => l.remindersSection, _remindersPage),
        ),
        if (widget.autoBackup case final backup?)
          ListenableBuilder(
            listenable: backup,
            builder: (context, _) => backupRow(),
          )
        else
          backupRow(),
        _sectionRow(
          key: const Key('section-ai'),
          icon: Icons.auto_awesome_outlined,
          title: l10n.aiSection,
          summary: _aiSummary(l10n),
          onTap: () => _open((l) => l.aiSection, _aiPage),
        ),
        _sectionRow(
          key: const Key('section-about'),
          icon: Icons.info_outline,
          title: l10n.aboutSection,
          summary: l10n.versionLabel(appVersion),
          onTap: () => _open((l) => l.aboutSection, _aboutPage),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.settings,
          style: VuseType.screenTitle.copyWith(color: VuseColors.onSurface),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : PageBody(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  if (_update case final update?)
                    _updateSection(context, update),
                  if (widget.googleClient.isNotEmpty || _account != null)
                    _accountSection(context),
                  const SizedBox(height: 20),
                  _sectionRows(context),
                ],
              ),
      ),
    );
  }
}

class _SectionPage extends StatelessWidget {
  const _SectionPage({
    required this.title,
    required this.listenable,
    required this.pageBuilder,
  });
  final _Copy title;
  final Listenable listenable;
  final List<Widget> Function(BuildContext context) pageBuilder;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        title(context.l10n),
        style: VuseType.screenTitle.copyWith(color: VuseColors.onSurface),
      ),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) => PageBody(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
          children: pageBuilder(context),
        ),
      ),
    ),
  );
}
