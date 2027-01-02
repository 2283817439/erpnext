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
    String type,
    Map<String, dynamic> payload, {
    String? clientRef,
  }) async {
    final requestedRef = clientRef?.trim();
    if (requestedRef != null && requestedRef.isEmpty) {
      throw ArgumentError.value(clientRef, 'clientRef', '不能为空');
    }
    final items = list();
    if (requestedRef != null) {
      for (final existing in items) {
        if (existing.clientRef == requestedRef) return existing;
      }
    }
    final op = QueuedOperation(
      clientRef: requestedRef ?? newClientRef(),
      type: type,
      payload: payload,
      createdAt: DateTime.now(),
    );
    items.add(op);
    await _save(items);
    return op;
  }

  Future<void> _save(List<QueuedOperation> items) {
    return _prefs.setString(
        _kQueue, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  /// 批量提交（连续扫码整批同步）：服务端逐条 client_ref 去重，
  /// 只把回报 ok（含 duplicate）的出队，失败条目留队并写回原因。
  /// 批量接口不可用（旧服务端 404）时回退逐条保序提交。
  Future<FlushResult> flush(ErpNextClient client) async {
    final items = list();
    if (items.isEmpty) {
      return const FlushResult(sent: 0, remaining: 0);
    }
    try {
      final results = await client.submitBatch(
        items.map((op) => op.toRequest()).toList(),
      );
      final okRefs = <String>{};
      final errors = <String, String>{};
      for (final r in results) {
        final ref = '${r['client_ref']}';
        if (r['ok'] == true) {
          okRefs.add(ref);
        } else {
          errors[ref] = '${r['error'] ?? '服务端回报失败'}';
        }
      }
      var sent = 0;
      items.removeWhere((op) {
        if (okRefs.contains(op.clientRef)) {
          sent++;
          return true;
        }
        op.attempts++;
        op.lastError = errors[op.clientRef] ?? '服务端未回报该条';
        return false;
      });
      await _save(items);
      return FlushResult(
        sent: sent,
        remaining: items.length,
        error: items.isEmpty ? null : items.first.lastError,
      );
    } on ApiException catch (e) {
      if (e.isNetworkError || e.isAuthError) {
        for (final op in items) {
          op.attempts++;
          op.lastError = e.toString();
        }
        await _save(items);
        return FlushResult(sent: 0, remaining: items.length, error: '$e');
      }
      // 批量接口未就绪：逐条保序回退
      var sent = 0;
      String? error;
      while (items.isNotEmpty) {
        final op = items.first;
        try {
          await client.submitOperation(op.toRequest());
          items.removeAt(0);
          sent++;
          await _save(items);
        } on ApiException catch (e2) {
          op.attempts++;
          op.lastError = e2.toString();
          error = e2.toString();
          await _save(items);
          break;
        }
      }
      return FlushResult(sent: sent, remaining: items.length, error: error);
    }
  }
}
