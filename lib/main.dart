import 'package:flutter/material.dart';

import 'inbox/inboxManager.dart';
import 'theme/appTheme.dart';
import 'trust/trustStore.dart';
import 'ui/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FileShareApp());
}

class FileShareApp extends StatelessWidget {
  const FileShareApp({
    super.key,
    this.trustStore,
    this.inboxManager,
    this.enableDiscovery = true,
  });

  final TrustStore? trustStore;
  final InboxManager? inboxManager;
  final bool enableDiscovery;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FileShare',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      home: HomeScreen(
        trustStore: trustStore,
        inboxManager: inboxManager,
        enableDiscovery: enableDiscovery,
      ),
    );
  }
}
