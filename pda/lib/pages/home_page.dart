import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../services/bluetooth_printer.dart';
import '../services/erpnext_client.dart';
import '../services/offline_queue.dart';
import '../services/scanner_service.dart';
import 'login_page.dart';
import 'settings_page.dart';

/// 扫码作业页：硬件广播扫码 + 键盘楔子兜底 → 查询物料/批次 →
/// 确认作业入离线队列（client_ref 幂等）→ 同步；标签走蓝牙原始指令。
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.config, required this.queue});

  final AppConfig config;
  final OfflineQueue queue;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _wedgeCtrl = TextEditingController();
  final _wedgeFocus = FocusNode();
  StreamSubscription<String>? _scanSub;

  String? _lastCode;
  LookupResult? _lookup;
  String? _status;
  bool _busy = false;
  String _labelSize = '60x40';

  ErpNextClient get _client => ErpNextClient(widget.config);
  int get _pending => widget.queue.list().length;

  @override
  void initState() {
    super.initState();
    _scanSub = ScannerService.instance.scans.listen(_onCode);
    if (!ScannerService.instance.isInitialized) {
      _status = '硬件扫码未就绪（${ScannerService.instance.initError ?? '未初始化'}），'
          '可用键盘楔子/手工输入兜底';
    }
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _wedgeCtrl.dispose();
    _wedgeFocus.dispose();
    super.dispose();
  }

  Future<void> _onCode(String code) async {
    setState(() {
      _lastCode = code;
      _lookup = null;
      _busy = true;
      _status = '查询中：$code';
    });
    try {
      final result = await _client.lookup(code);
      if (!mounted) return;
      setState(() {
        _lookup = result;
        _status = '查询命中（来源：${result.source}）';
      });
    } catch (e) {
      if (mounted) setState(() => _status = '查询失败：$e');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _wedgeFocus.requestFocus();
      }
    }
  }

  /// 确认作业：先入离线队列再尝试同步。断网时留在队列，
  /// client_ref 不变，重试不会在服务端重复记账。
  Future<void> _confirm() async {
    final code = _lastCode;
    if (code == null) return;
    final op = await widget.queue.enqueue('scan_confirm', {
      'code': code,
      'lookup_source': _lookup?.source,
      'item_code': _lookup?.data['item_code'] ?? _lookup?.data['item'],
      'batch_no': _lookup?.data['batch_id'] ?? _lookup?.data['name'],
    });
    setState(() => _status = '已入队 ${op.clientRef}，尝试同步…');
    await _flush();
  }

  Future<void> _flush() async {
    setState(() => _busy = true);
    final result = await widget.queue.flush(_client);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = result.error == null
          ? '同步完成：发送 ${result.sent} 条，队列剩 ${result.remaining} 条'
          : '同步中断：已发 ${result.sent} 条，剩 ${result.remaining} 条。${result.error}';
    });
  }

  /// 打印标签：取服务端原始指令 base64 → 解码 → 蓝牙写入。
  /// 后端 label_raw 未实现或未选打印机时明示，不本地拼假标签。
  Future<void> _printLabel() async {
    final code = _lastCode;
    if (code == null) return;
    final address = widget.config.printerAddress;
    if (address.isEmpty) {
      setState(() => _status = '未设置蓝牙标签机：先到设置页选择（真机未验）');
      return;
    }
    setState(() {
      _busy = true;
      _status = '取标签指令并打印…';
    });
    try {
      final label =
          await _client.fetchLabelRaw(code: code, size: _labelSize);
      await BluetoothPrinter().printLabelBase64(
        address: address,
        mode: widget.config.printerMode,
        rawBase64: label.rawBase64,
      );
      if (mounted) {
        setState(() => _status = '已发送标签指令（${label.format}，$_labelSize）');
      }
    } catch (e) {
      if (mounted) setState(() => _status = '打印失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    await _client.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            LoginPage(config: widget.config, queue: widget.queue),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queueItems = widget.queue.list();
    return Scaffold(
      appBar: AppBar(
        title: Text('磐枢 PDA · ${widget.config.user ?? ''}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => SettingsPage(config: widget.config)),
            ),
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: _logout),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 键盘楔子兜底：PDA 扫码枪切到键盘模式时条码打进这里，
          // 回车触发；也可手工输入。保持聚焦是楔子模式的前提。
          TextField(
            controller: _wedgeCtrl,
            focusNode: _wedgeFocus,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '扫码（硬件广播或键盘楔子/手工输入后回车）',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (value) {
              _wedgeCtrl.clear();
              if (value.trim().isNotEmpty) _onCode(value.trim());
            },
          ),
          const SizedBox(height: 12),
          if (_lastCode != null)
            Text('最近条码：$_lastCode',
                style: Theme.of(context).textTheme.titleMedium),
          if (_status != null) ...[
            const SizedBox(height: 8),
            SelectableText(_status!),
          ],
          if (_lookup != null) ...[
            const SizedBox(height: 12),
            Text('查询结果（来源：${_lookup!.source}）'),
            SelectableText(
              const JsonEncoder.withIndent('  ').convert(_lookup!.data),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: (_busy || _lastCode == null) ? null : _confirm,
                child: const Text('确认作业（入队并同步）'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _flush,
                child: Text('同步队列（$_pending 条）'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('标签尺寸：'),
              DropdownButton<String>(
                value: _labelSize,
                items: const [
                  DropdownMenuItem(value: '40x30', child: Text('40×30')),
                  DropdownMenuItem(value: '60x40', child: Text('60×40')),
                  DropdownMenuItem(value: '100x60', child: Text('100×60')),
                  DropdownMenuItem(value: '100x130', child: Text('100×130')),
                ],
                onChanged: (v) =>
                    setState(() => _labelSize = v ?? _labelSize),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: (_busy || _lastCode == null) ? null : _printLabel,
                child: const Text('蓝牙打印标签'),
              ),
            ],
          ),
          if (queueItems.isNotEmpty) ...[
            const Divider(height: 32),
            const Text('离线队列（client_ref 幂等，同步成功自动出队）'),
            for (final op in queueItems)
              ListTile(
                dense: true,
                title: Text('${op.type} · ${op.payload['code'] ?? ''}'),
                subtitle: Text(
                  '${op.clientRef} · 尝试 ${op.attempts} 次'
                  '${op.lastError == null ? '' : ' · ${op.lastError}'}',
                ),
              ),
          ],
        ],
      ),
    );
  }
}
