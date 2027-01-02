import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';
import '../services/bluetooth_printer.dart';
import '../services/erpnext_client.dart';
import '../services/offline_queue.dart';
import '../services/scan_draft_store.dart';
import '../services/scanner_service.dart';
import '../widgets/scan_viewfinder.dart';
import 'login_page.dart';
import 'settings_page.dart';

/// 已扫清单一行（借 GreaterWMS 列表累计思路新写，并补它缺的逐扫累计）：
/// 同一码再扫不新增行、计数 +1；数量可改，提交前整批确认。
class ScanEntry {
  ScanEntry({
    required this.code,
    required this.clientRef,
    this.lookup,
    this.scanCount = 1,
    this.qty = 1,
    this.error,
  });

  factory ScanEntry.fromDraft(ScanDraftEntry draft) => ScanEntry(
        code: draft.code,
        clientRef: draft.clientRef,
        lookup: draft.lookupSource == null
            ? null
            : LookupResult(
                source: draft.lookupSource!,
                data: draft.lookupData,
              ),
        scanCount: draft.scanCount,
        qty: draft.qty,
        error: draft.error,
      );

  final String code;
  final String clientRef;
  LookupResult? lookup;
  int scanCount;
  double qty;
  String? error;

  String get title {
    final d = lookup?.data ?? const {};
    final name = d['item_name'] ?? d['warehouse_name'] ?? '';
    final type = d['code_type'] ?? lookup?.source ?? '';
    return name.toString().isEmpty ? code : '$code · $name（$type）';
  }

  ScanDraftEntry toDraft() => ScanDraftEntry(
        clientRef: clientRef,
        code: code,
        scanCount: scanCount,
        qty: qty,
        lookupSource: lookup?.source,
        lookupData: lookup?.data ?? const {},
        error: error,
      );
}

/// 扫码作业页：取景框状态机（LBXScan 思路）+ 已扫清单累计/数量确认/
/// 整批提交（GreaterWMS 思路）+ 离线队列 client_ref 幂等。
/// 硬件广播扫码为主，键盘楔子/手动输入兜底；相机与相册识别未接入，
/// 按钮明示禁用，不伪造功能。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.config,
    required this.queue,
    required this.draftStore,
  });

  final AppConfig config;
  final OfflineQueue queue;
  final ScanDraftStore draftStore;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _wedgeCtrl = TextEditingController();
  final _wedgeFocus = FocusNode();
  StreamSubscription<ScanEvent>? _scanSub;

  final List<ScanEntry> _entries = [];
  Future<void> _draftWriteTail = Future<void>.value();
  String? _status;
  bool _busy = false;
  bool _continuous = true;
  bool _flashOn = false;
  String _labelSize = '60x40';
  ViewfinderState _vfState = ViewfinderState.scanning;

  ErpNextClient get _client => ErpNextClient(widget.config);
  int get _pending => widget.queue.list().length;
  int get _totalScans => _entries.fold(0, (s, e) => s + e.scanCount);

  Future<void> _persistDraft() {
    final snapshot = _entries.map((entry) => entry.toDraft()).toList();
    _draftWriteTail = _draftWriteTail
        .catchError((Object _) {})
        .then((_) async {
          try {
            await widget.draftStore.save(snapshot);
          } catch (error) {
            if (mounted) {
              setState(() => _status = '本地扫码草稿保存失败：$error');
            }
          }
        });
    return _draftWriteTail;
  }

  @override
  void initState() {
    super.initState();
    _entries.addAll(widget.draftStore.list().map(ScanEntry.fromDraft));
    if (widget.draftStore.loadError != null) {
      _status = '${widget.draftStore.loadError}；原始数据已保留，请勿清除应用数据';
    } else if (_entries.isNotEmpty) {
      _status = '已恢复上次未确认清单：${_entries.length} 种、$_totalScans 件';
    }
    _scanSub = ScannerService.instance.events.listen(_onEvent);
    if (!ScannerService.instance.isInitialized) {
      final scannerStatus =
          '硬件扫码未就绪（${ScannerService.instance.initError ?? '未初始化'}），'
          '可用键盘楔子/手动输入兜底';
      _status = _status == null ? scannerStatus : '$_status；$scannerStatus';
    }
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _wedgeCtrl.dispose();
    _wedgeFocus.dispose();
    super.dispose();
  }

  void _feedback({required bool ok}) {
    // 成功短震、失败长震（补 LBXScan/GreaterWMS 声震反馈缺失）
    HapticFeedback.vibrate();
    if (!ok) {
      Future.delayed(
          const Duration(milliseconds: 180), HapticFeedback.vibrate);
    }
    SystemSound.play(ok ? SystemSoundType.click : SystemSoundType.alert);
  }

  Future<void> _onEvent(ScanEvent event) async {
    final existing =
        _entries.where((e) => e.code == event.code).firstOrNull;
    if (existing != null) {
      // 重复扫同一码：累计计数，不新增行（连续收货/拣货逐箱累计）
      setState(() {
        existing.scanCount++;
        existing.qty = existing.scanCount.toDouble();
        _status = '已累计 ${event.code} ×${existing.scanCount}';
        _vfState = ViewfinderState.success;
      });
      _feedback(ok: true);
      await _persistDraft();
      _resetViewfinder();
      return;
    }
    final entry = ScanEntry(
      code: event.code,
      clientRef: OfflineQueue.newClientRef(),
    );
    setState(() {
      _entries.insert(0, entry);
      _busy = true;
      _status = '查询中：${event.code}';
    });
    await _persistDraft();
    try {
      final result = await _client.lookup(event.code);
      if (!mounted) return;
      setState(() {
        entry.lookup = result;
        if (result.data['found'] == false) {
          entry.error = '${result.data['message'] ?? '未找到'}';
          _status = '扫码未命中：${event.code}（${entry.error}）';
          _vfState = ViewfinderState.failed;
          _feedback(ok: false);
        } else {
          _status = '命中 ${entry.title}，已扫 $_totalScans 件 / ${_entries.length} 种';
          _vfState = ViewfinderState.success;
          _feedback(ok: true);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        entry.error = '$e';
        _status = '查询失败：$e（条目已保留，可重试或删除）';
        _vfState = ViewfinderState.failed;
      });
      _feedback(ok: false);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _persistDraft();
        _wedgeFocus.requestFocus();
        _resetViewfinder();
      }
    }
    if (!_continuous) {
      setState(() => _vfState = ViewfinderState.paused);
    }
  }

  void _resetViewfinder() {
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted && _continuous) {
        setState(() => _vfState = ViewfinderState.scanning);
      }
    });
  }

  void _submitWedge(String value, ScanSource source) {
    final code = value.trim();
    if (code.isEmpty) return;
    final accepted = ScannerService.instance.emit(code, source);
    if (!accepted) {
      setState(() => _status = '重复扫码已拦截（冷却期内）：$code');
      _feedback(ok: false);
    }
  }

  Future<void> _manualInput() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动输入条码'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '标签破损/反光扫不出时手工录入，走同一校验',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: const Text('确认')),
        ],
      ),
    );
    if (code != null && code.trim().isNotEmpty) {
      _submitWedge(code, ScanSource.manual);
    }
  }

  void _undoLast() {
    if (_entries.isEmpty) return;
    setState(() {
      final first = _entries.first;
      if (first.scanCount > 1) {
        first.scanCount--;
        first.qty = first.scanCount.toDouble();
        _status = '已撤销一件：${first.code} ×${first.scanCount}';
      } else {
        _entries.removeAt(0);
        _status = '已移除：${first.code}';
      }
    });
    unawaited(_persistDraft());
  }

  /// 整批确认：清单逐行入离线队列（各自 client_ref），再批量同步。
  /// 断网留在队列，服务端逐条去重，重发不重复记账。
  Future<void> _confirmBatch() async {
    if (_entries.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认提交本批扫码？'),
        content: Text('共 ${_entries.length} 种、$_totalScans 件。'
            '提交后清单清空，未同步的留在离线队列。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('确认提交')),
        ],
      ),
    );
    if (ok != true) return;
    for (final e in _entries) {
      await widget.queue.enqueue(
        'scan_confirm',
        {
          'code': e.code,
          'scan_count': e.scanCount,
          'qty': e.qty,
          'code_type': e.lookup?.data['code_type'],
          'item_code': e.lookup?.data['item_code'],
          'batch_no': e.lookup?.data['batch_no'],
          'warehouse': e.lookup?.data['warehouse'],
        },
        clientRef: e.clientRef,
      );
    }
    setState(() {
      _entries.clear();
      _status = '本批已入队，尝试同步…';
    });
    await _persistDraft();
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

  /// 打印最近一条的标签：取服务端原始指令 base64 → 蓝牙写入。
  Future<void> _printLabel() async {
    if (_entries.isEmpty) return;
    final code = _entries.first.code;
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
        builder: (_) => LoginPage(
          config: widget.config,
          queue: widget.queue,
          draftStore: widget.draftStore,
        ),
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
        padding: const EdgeInsets.all(12),
        children: [
          ScanViewfinder(
            state: _vfState,
            hint: ScannerService.instance.isInitialized
                ? '硬件扫码就绪：把码对准扫码头，或用下方输入兜底'
                : '硬件扫码未就绪：键盘楔子/手动输入兜底（相机未接入）',
          ),
          const SizedBox(height: 8),
          // 底部大按钮区（借 LBXScan 底部栏思路，戴手套可按，带文字标签）
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _manualInput,
                  icon: const Icon(Icons.keyboard),
                  label: const Text('手动输入'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  // 相机未接入：闪光灯无硬件可控，明示禁用不伪造开关
                  onPressed: null,
                  icon: Icon(_flashOn ? Icons.flash_on : Icons.flash_off),
                  label: const Text('闪光灯（相机未接入）'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.photo_library),
                  label: const Text('相册识别（未接入）'),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const Text('连续扫码'),
              Switch(
                value: _continuous,
                onChanged: (v) => setState(() {
                  _continuous = v;
                  _vfState =
                      v ? ViewfinderState.scanning : ViewfinderState.paused;
                }),
              ),
              const Spacer(),
              Text('已扫 $_totalScans 件 / ${_entries.length} 种'),
              IconButton(
                tooltip: '撤销上一件',
                onPressed: _entries.isEmpty ? null : _undoLast,
                icon: const Icon(Icons.undo),
              ),
            ],
          ),
          // 键盘楔子兜底：保持聚焦，扫码枪键盘模式条码打进这里回车触发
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
              _submitWedge(value, ScanSource.wedge);
            },
          ),
          if (_status != null) ...[
            const SizedBox(height: 8),
            SelectableText(_status!),
          ],
          const SizedBox(height: 12),
          if (_entries.isEmpty)
            const Text('已扫清单为空：扫第一箱开始累计')
          else
            for (final e in _entries)
              Card(
                child: ListTile(
                  title: Text(e.title),
                  subtitle: Text(e.error != null
                      ? '异常：${e.error}'
                      : '已扫 ×${e.scanCount}'),
                  trailing: SizedBox(
                    width: 150,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove),
                          onPressed: () {
                            if (e.qty > 0) setState(() => e.qty--);
                            unawaited(_persistDraft());
                          },
                        ),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('${e.code}-${e.scanCount}'),
                            initialValue: '${e.qty}',
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: '数量', isDense: true),
                            onChanged: (v) {
                              e.qty = double.tryParse(v) ?? e.qty;
                              unawaited(_persistDraft());
                            },
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add),
                          onPressed: () {
                            setState(() => e.qty++);
                            unawaited(_persistDraft());
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: (_busy || _entries.isEmpty) ? null : _confirmBatch,
                child: const Text('整批确认提交'),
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
                onPressed: (_busy || _entries.isEmpty) ? null : _printLabel,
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
