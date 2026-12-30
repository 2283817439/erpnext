import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_plugin_pda_scanner/pda_utils.dart';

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

  final _controller = StreamController<String>.broadcast();
  bool _initialized = false;
  String? initError;

  /// 扫码结果流（已去空白、去空码）。键盘楔子模式不走这里，
  /// 由扫码页的输入框 onSubmitted 兜底。
  Stream<String> get scans => _controller.stream;
  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    try {
      await PdaUtils.init();
      PdaUtils.on(_tag, (String code, PdaDataType type) {
        final trimmed = code.trim();
        if (trimmed.isNotEmpty) _controller.add(trimmed);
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
