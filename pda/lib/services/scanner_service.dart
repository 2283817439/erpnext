import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_plugin_pda_scanner/pda_utils.dart';

/// 扫码来源（借 LBXScan 结果模型思路新写：内容+来源+时间，见
/// docs/borrowing-map.md）。相机/相册未接入时只有 hardware/wedge/manual。
enum ScanSource { hardware, wedge, manual, camera, album }

/// 一次扫码事件。带单调递增序号：同一码重复扫也能触发页面逻辑
/// （借 GreaterWMS 用时间戳当触发器的思路，但序号不依赖服务端时钟）。
class ScanEvent {
  const ScanEvent({
    required this.code,
    required this.source,
    required this.seq,
    required this.at,
  });

  final String code;
  final ScanSource source;
  final int seq;
  final DateTime at;
}

/// PDA 硬件扫码适配层——全工程唯一 import 扫码插件的文件。
///
/// 插件：用户 fork 2283817439/flutter_plugin_pda_scanner（MIT，
/// 23 种广播 + 斑马/东集 SDK，来源登记见 README.md）。
/// 已核的上游 API 形态：PdaUtils.init() / PdaUtils.off(tag) /
/// PdaUtils.isThisPDASupported()。
///
/// TODO(首次构建/真机核): fork 的订阅回调签名以 fork README 为准；
/// 下方按 PdaUtils.on(tag, (String code, PdaDataType type) {...}) 书写，
/// 若 fork 签名不同，只改本文件这一处，其余页面不受影响。
/// 广播机型（各品牌 action/extra、斑马 DataWedge、东集 SDK）均未真机验证。
class ScannerService {
  ScannerService._();

  static final ScannerService instance = ScannerService._();

  static const _tag = 'panhub_scan';

  /// 同码去重冷却：连续扫码时同一标签停在镜头/枪口前不反复上报
  /// （补 LBXScan/GreaterWMS 连续扫码无去重的缺口）。冷却后重扫有效。
  static const dedupeWindow = Duration(milliseconds: 800);

  final _controller = StreamController<ScanEvent>.broadcast();
  bool _initialized = false;
  int _seq = 0;
  String? _lastCode;
  DateTime? _lastAt;
  String? initError;

  /// 扫码事件流（已去空白、去空码、同码冷却去重）。
  Stream<ScanEvent> get events => _controller.stream;
  bool get isInitialized => _initialized;

  /// 统一入口：硬件广播、键盘楔子、手动输入、相机、相册都走这里，
  /// 业务层只订阅 events，不区分来源写两遍。返回是否被接受
  /// （false = 同码冷却期内重复，页面应提示「重复扫码」而非静默吞）。
  bool emit(String code, ScanSource source) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return false;
    final now = DateTime.now();
    if (trimmed == _lastCode &&
        _lastAt != null &&
        now.difference(_lastAt!) < dedupeWindow) {
      return false;
    }
    _lastCode = trimmed;
    _lastAt = now;
    _controller.add(ScanEvent(
      code: trimmed,
      source: source,
      seq: ++_seq,
      at: now,
    ));
    return true;
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      await PdaUtils.init();
      PdaUtils.on(_tag, (String code, PdaDataType type) {
        emit(code, ScanSource.hardware);
      });
      _initialized = true;
      initError = null;
    } catch (e) {
      // 非 PDA 设备/模拟器上插件初始化失败是预期情况：
      // 不崩溃，页面明示「硬件扫码未就绪」并保留键盘楔子/手工输入。
      initError = '$e';
      debugPrint('PDA 扫码插件初始化失败（改用键盘楔子兜底）: $e');
    }
  }

  Future<bool> isSupported() async {
    if (!_initialized) return false;
    try {
      return await PdaUtils.isThisPDASupported();
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_initialized) {
      try {
        PdaUtils.off(_tag);
      } catch (_) {
        // 退出时取消订阅失败不阻塞关机流程。
      }
    }
    _controller.close();
  }
}
