import 'package:flutter/material.dart';

import 'config/app_config.dart';
import 'pages/home_page.dart';
import 'pages/login_page.dart';
import 'services/offline_queue.dart';
import 'services/scan_draft_store.dart';
import 'services/scanner_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();
  final queue = await OfflineQueue.load();
  final draftStore = await ScanDraftStore.load();
  // 硬件扫码初始化失败不阻塞启动：扫码页明示并保留键盘楔子兜底。
  await ScannerService.instance.init();
  runApp(PanhubPdaApp(config: config, queue: queue, draftStore: draftStore));
}

class PanhubPdaApp extends StatelessWidget {
  const PanhubPdaApp({
    super.key,
    required this.config,
    required this.queue,
    required this.draftStore,
  });

  final AppConfig config;
  final OfflineQueue queue;
  final ScanDraftStore draftStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '磐枢 PDA',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF14532D),
        useMaterial3: true,
      ),
      home: config.isLoggedIn
          ? HomePage(config: config, queue: queue, draftStore: draftStore)
          : LoginPage(
              config: config,
              queue: queue,
              draftStore: draftStore,
            ),
    );
  }
}
