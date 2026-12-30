import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'erpnext_client.dart';

/// 一条待提交的 PDA 作业。
///
/// [clientRef] 在入队时生成且永不变更：断网重试、App 重启后重发都带同一个
/// client_ref，服务端按它唯一去重（契约见 README），保证幂等不重复记账。
class QueuedOperation {
  QueuedOperation({
    required this.clientRef,
    required this.type,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  final String clientRef;

  /// 作业类型，如 scan_confirm / receiving / picking（业务定版后扩展）。
  final String type;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  int attempts;
  String? lastError;

  Map<String, dynamic> toJson() => {
        'client_ref': clientRef,
        'type': type,
        'payload': payload,
        'created_at': createdAt.toIso8601String(),
        'attempts': attempts,
        'last_error': lastError,
      };

  factory QueuedOperation.fromJson(Map<String, dynamic> json) {
    return QueuedOperation(
      clientRef: '${json['client_ref']}',
      type: '${json['type']}',
      payload: (json['payload'] as Map?)?.map(
            (k, v) => MapEntry('$k', v),
          ) ??
          {},
      createdAt:
          DateTime.tryParse('${json['created_at']}') ?? DateTime.now(),
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      lastError: json['last_error'] as String?,
    );
  }

  /// 发给服务端的报文：payload 原样 + client_ref + type。
  Map<String, dynamic> toRequest() => {
        ...payload,
        'client_ref': clientRef,
        'type': type,
      };
}

class FlushResult {
  const FlushResult({required this.sent, required this.remaining, this.error});

  final int sent;
  final int remaining;
  final String? error;
}

/// 离线队列：SharedPreferences 持久化（骨架期；量大后 TODO 迁 SQLite/drift）。
class OfflineQueue {
  OfflineQueue(this._prefs);

  final SharedPreferences _prefs;
  static const _kQueue = 'offline_queue_v1';
  static final _random = Random.secure();

  static Future<OfflineQueue> load() async {
    return OfflineQueue(await SharedPreferences.getInstance());
  }

  /// 生成全局唯一的 client_ref（时间戳 + 随机数，无需 uuid 依赖）。
  static String newClientRef() {
    final ts = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final rand = List.generate(
      4,
      (_) => _random.nextInt(1 << 16).toRadixString(16).padLeft(4, '0'),
    ).join();
    return 'pda-$ts-$rand';
  }

  List<QueuedOperation> list() {
    final raw = _prefs.getString(_kQueue);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => QueuedOperation.fromJson(
              e.map((k, v) => MapEntry('$k', v))))
          .toList();
    } catch (_) {
      // 本地数据损坏时不静默丢弃到无痕：返回空但保留原值供排查。
      // TODO: 损坏时上报/备份到 offline_queue_corrupt 键。
      return [];
    }
  }

  Future<QueuedOperation> enqueue(
      String type, Map<String, dynamic> payload) async {
    final op = QueuedOperation(
      clientRef: newClientRef(),
      type: type,
      payload: payload,
      createdAt: DateTime.now(),
    );
    final items = list()..add(op);
    await _save(items);
    return op;
  }

  Future<void> _save(List<QueuedOperation> items) {
    return _prefs.setString(
        _kQueue, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  /// 按入队顺序逐条提交；成功（含服务端 duplicate）出队，
  /// 首条失败即停（保序，避免后单先记账），失败原因写回队列。
  Future<FlushResult> flush(ErpNextClient client) async {
    final items = list();
    var sent = 0;
    String? error;
    while (items.isNotEmpty) {
      final op = items.first;
      try {
        await client.submitOperation(op.toRequest());
        items.removeAt(0);
        sent++;
        await _save(items);
      } on ApiException catch (e) {
        op.attempts++;
        op.lastError = e.toString();
        error = e.toString();
        await _save(items);
        break;
      }
    }
    return FlushResult(sent: sent, remaining: items.length, error: error);
  }
}
