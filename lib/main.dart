import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/auto_backup.dart';
import 'data/session_store.dart';
import 'data/share_inbox.dart';
import 'ui/app.dart';
import 'ui/l10n.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const VuseBootstrap());
}

class VuseBootstrap extends StatefulWidget {
  const VuseBootstrap({super.key});

  @override
  State<VuseBootstrap> createState() => _VuseBootstrapState();
}

typedef _Library = ({BackedUpRepository store, AutoBackup backup});

class _VuseBootstrapState extends State<VuseBootstrap> {
  final _language = ValueNotifier(const Locale('en'));
  final _themeMode = ValueNotifier(ThemeMode.system);
  final _shares = DeviceShareInbox();
  late Future<_Library> _store = _open();

  Future<_Library> _open() async {
    final store = await SessionStore.open();
    try {
      final code = await store.setting(languageSetting);
      if (appLanguages.containsKey(code)) _language.value = Locale(code!);
    } catch (_) {
      _language.value = const Locale('en');
    }
    try {
      _themeMode.value = themeModeFrom(await store.setting(themeSetting));
    } catch (_) {
      _themeMode.value = ThemeMode.system;
    }
    final backup = AutoBackup(store: store);
    await backup.load();
    return (store: BackedUpRepository(store, backup), backup: backup);
  }

  @override
  void dispose() {
    _language.dispose();
    _themeMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return VuseApp(
      language: _language,
      theme: vuseTheme(Brightness.light),
      darkTheme: vuseTheme(Brightness.dark),
      themeMode: _themeMode,
      home: FutureBuilder<_Library>(
        future: _store,
        builder: (context, snapshot) {
          if (snapshot.data case final library?) {
            return VuseHome(
              store: library.store,
              autoBackup: library.backup,
              shareInbox: _shares,
              welcome: true,
            );
          }
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: snapshot.hasError
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              context.l10n.localLibraryOpenFailed,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: () => setState(() => _store = _open()),
                              child: Text(context.l10n.tryAgain),
                            ),
                          ],
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
