import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 一条尚未确认提交的扫码草稿。clientRef 在首次扫描时生成，
/// 转入离线队列时继续复用，避免进程中断后重复入队。
class ScanDraftEntry {
  const ScanDraftEntry({
    required this.clientRef,
    required this.code,
    this.scanCount = 1,
    this.qty = 1,
    this.lookupSource,
    this.lookupData = const <String, dynamic>{},
    this.error,
  });

  final String clientRef;
  final String code;
  final int scanCount;
  final double qty;
  final String? lookupSource;
  final Map<String, dynamic> lookupData;
  final String? error;

  Map<String, dynamic> toJson() => {
        'client_ref': clientRef,
        'code': code,
        'scan_count': scanCount,
        'qty': qty,
        'lookup_source': lookupSource,
        'lookup_data': lookupData,
        'error': error,
      };

  factory ScanDraftEntry.fromJson(Map<String, dynamic> json) {
    final rawData = json['lookup_data'];
    final lookupData = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final rawCount = json['scan_count'];
    final rawQty = json['qty'];
    return ScanDraftEntry(
      clientRef: '${json['client_ref'] ?? ''}',
      code: '${json['code'] ?? ''}',
      scanCount: rawCount is num ? rawCount.toInt() : 1,
      qty: rawQty is num ? rawQty.toDouble() : 1,
      lookupSource: json['lookup_source'] as String?,
      lookupData: lookupData,
      error: json['error'] as String?,
    );
  }
}

/// 持久化尚未确认的扫码清单，App 重启后可恢复现场作业。
class ScanDraftStore {
  ScanDraftStore(this._prefs);

  static const _key = 'pda_scan_draft_v1';
  final SharedPreferences _prefs;
  String? _loadError;

  String? get loadError => _loadError;

  static Future<ScanDraftStore> load() async {
    return ScanDraftStore(await SharedPreferences.getInstance());
  }

  List<ScanDraftEntry> list() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        throw const FormatException('扫码草稿不是列表');
      }
      if (decoded.any((entry) => entry is! Map)) {
        throw const FormatException('扫码草稿包含无效条目');
      }
      final entries = decoded
          .cast<Map>()
          .map((entry) => ScanDraftEntry.fromJson(
              entry.map((key, value) => MapEntry('$key', value))))
          .toList();
      if (entries.any((entry) =>
          entry.code.trim().isEmpty || entry.clientRef.trim().isEmpty)) {
        throw const FormatException('扫码草稿缺少条码或 client_ref');
      }
      _loadError = null;
      return entries;
    } catch (error) {
      // 原始值保留；后续 save 会拒绝覆盖，避免损坏时静默丢失现场数据。
      _loadError = '无法读取本地扫码草稿：$error';
      return [];
    }
  }

  Future<void> save(List<ScanDraftEntry> entries) async {
    if (_loadError != null) throw StateError(_loadError!);
    final saved = await _prefs.setString(
      _key,
      jsonEncode(entries.map((entry) => entry.toJson()).toList()),
    );
    if (!saved) throw StateError('系统未能保存本地扫码草稿');
  }
}
