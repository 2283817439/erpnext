import 'package:shared_preferences/shared_preferences.dart';

/// 本地配置：服务器地址、session、打印机。
///
/// 注意：sid 暂存 SharedPreferences 只是骨架期做法（PDA 为厂内专用设备）。
/// TODO(上线前): 迁到 flutter_secure_storage 或 Android Keystore 加密存储。
class AppConfig {
  AppConfig(this._prefs);

  final SharedPreferences _prefs;

  static const _kServerUrl = 'server_url';
  static const _kSid = 'sid';
  static const _kUser = 'user';
  static const _kPrinterAddress = 'printer_address';
  static const _kPrinterMode = 'printer_mode'; // spp | ble

  /// 模拟器访问宿主机 8105 的默认地址；真机必须在设置页改成局域网 IP，
  /// 例如 http://192.168.1.10:8105（见 README「与 8105 对接」）。
  static const defaultServerUrl = 'http://10.0.2.2:8105';

  static Future<AppConfig> load() async {
    return AppConfig(await SharedPreferences.getInstance());
  }

  String get serverUrl => _prefs.getString(_kServerUrl) ?? defaultServerUrl;

  Future<void> setServerUrl(String value) =>
      _prefs.setString(_kServerUrl, normalizeServerUrl(value));

  /// 去掉尾部斜杠、补 http:// 前缀，避免拼 URL 时双斜杠。
  static String normalizeServerUrl(String raw) {
    var v = raw.trim();
    if (v.isEmpty) return v;
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'http://$v';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  String? get sid => _prefs.getString(_kSid);
  String? get user => _prefs.getString(_kUser);
  bool get isLoggedIn => (sid ?? '').isNotEmpty;

  Future<void> saveSession({required String sid, required String user}) async {
    await _prefs.setString(_kSid, sid);
    await _prefs.setString(_kUser, user);
  }

  Future<void> clearSession() async {
    await _prefs.remove(_kSid);
    await _prefs.remove(_kUser);
  }

  String get printerAddress => _prefs.getString(_kPrinterAddress) ?? '';
  String get printerMode => _prefs.getString(_kPrinterMode) ?? 'spp';

  Future<void> savePrinter(String address, String mode) async {
    await _prefs.setString(_kPrinterAddress, address.trim().toUpperCase());
    await _prefs.setString(_kPrinterMode, mode);
  }
}
