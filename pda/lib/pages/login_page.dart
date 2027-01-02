import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../services/erpnext_client.dart';
import '../services/offline_queue.dart';
import '../services/scan_draft_store.dart';
import 'home_page.dart';

/// 登录页：服务器地址 + ERPNext 账号，调 /api/method/login 建 session。
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.config,
    required this.queue,
    required this.draftStore,
  });

  final AppConfig config;
  final OfflineQueue queue;
  final ScanDraftStore draftStore;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _serverCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _serverCtrl.text = widget.config.serverUrl;
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.config.setServerUrl(_serverCtrl.text);
      final client = ErpNextClient(widget.config);
      await client.login(_userCtrl.text.trim(), _pwdCtrl.text);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => HomePage(
            config: widget.config,
            queue: widget.queue,
            draftStore: widget.draftStore,
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('磐枢 PDA 登录')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _serverCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '服务器地址',
              hintText: 'http://192.168.1.10:8105',
              helperText: '真机填局域网 IP；模拟器默认 10.0.2.2:8105',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _userCtrl,
            decoration: const InputDecoration(labelText: '账号'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pwdCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: '密码'),
            onSubmitted: (_) => _busy ? null : _login(),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _login,
            child: Text(_busy ? '登录中…' : '登录'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
