import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// ERPNext 接口异常。statusCode 为 null 表示网络层失败（断网/超时），
/// 离线队列据此判断是否值得重试。
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isNetworkError => statusCode == null;
  bool get isAuthError => statusCode == 401 || statusCode == 403;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// 扫码查询结果。[source] 明示数据来自哪条路径，不冒充已接通的业务接口。
class LookupResult {
  const LookupResult({required this.source, required this.data});

  /// pda_lookup（业务 whitelist）/ Batch / Item 等实际命中的来源。
  final String source;
  final Map<String, dynamic> data;
}

/// ERPNext（develop，deploy 端口 8105）客户端。
///
/// 鉴权：POST /api/method/login 拿 session cookie（sid），后续请求带 Cookie；
/// 写请求再带 X-Frappe-CSRF-Token（登录后向 frappe.client.get_csrf_token 取，
/// 取不到则不带——session 尚无 csrf_token 时 Frappe 不校验，见 README 未验项）。
class ErpNextClient {
  ErpNextClient(this.config, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final AppConfig config;
  final http.Client _http;
  String? _csrfToken;

  static const _timeout = Duration(seconds: 15);

  Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('${config.serverUrl}$path')
        .replace(queryParameters: query);
  }

  Map<String, String> _headers({bool json = false}) {
    return {
      if (json) 'Content-Type': 'application/json',
      'Accept': 'application/json',
      if ((config.sid ?? '').isNotEmpty) 'Cookie': 'sid=${config.sid}',
      if ((_csrfToken ?? '').isNotEmpty)
        'X-Frappe-CSRF-Token': _csrfToken!,
    };
  }

  /// 登录。成功后把 sid 存入本地配置，返回用户名。
  Future<String> login(String usr, String pwd) async {
    final resp = await _send(() => _http.post(
          _uri('/api/method/login'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'usr': usr, 'pwd': pwd},
        ));
    if (resp.statusCode != 200) {
      throw ApiException('登录失败：${_errorText(resp)}',
          statusCode: resp.statusCode);
    }
    final sid = _extractSid(resp.headers['set-cookie']);
    if (sid == null || sid == 'Guest') {
      throw ApiException('登录响应未带有效 sid cookie', statusCode: resp.statusCode);
    }
    await config.saveSession(sid: sid, user: usr);
    await _refreshCsrf();
    return usr;
  }

  Future<void> logout() async {
    try {
      await _send(() => _http.get(_uri('/api/method/logout'),
          headers: _headers()));
    } on ApiException {
      // 断网也允许本地退出；服务端 session 靠过期失效。
    }
    _csrfToken = null;
    await config.clearSession();
  }

  static String? _extractSid(String? setCookie) {
    if (setCookie == null) return null;
    final match = RegExp(r'(?:^|[,;]\s*)sid=([^;]+)').firstMatch(setCookie);
    return match?.group(1)?.trim();
  }

  Future<void> _refreshCsrf() async {
    try {
      final body = await _getJson('/api/method/frappe.client.get_csrf_token');
      final msg = body['message'];
      if (msg is String && msg.isNotEmpty) _csrfToken = msg;
    } on ApiException {
      // TODO(真机联调核): develop 上该 whitelist 是否存在、返回形态如何，
      // 未在 8105 实测；取不到时写请求不带 token，靠 Frappe 无 csrf 时放行。
      _csrfToken = null;
    }
  }

  /// 模块状态（后端已实现的 ping），用于设置页连通性自检。
  Future<Map<String, dynamic>> ping() async {
    final body =
        await _getJson('/api/method/erpnext.panhub_warehouse.api.ping');
    return _asMap(body['message']);
  }

  /// 扫码查询物料/批次。
  ///
  /// 先调业务 whitelist `pda_lookup`（服务端分类 code_type）；
  /// 未实现（404）或无此方法时回退原生资源接口：先按批次号查 Batch，
  /// 再按物料编码查 Item。回退命中的 [LookupResult.source] 会明示来源。
  Future<LookupResult> lookup(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) throw ApiException('条码为空');
    try {
      final body = await _postJson(
        '/api/method/erpnext.panhub_warehouse.pda_api.pda_lookup',
        {'code': trimmed},
      );
      return LookupResult(source: 'pda_lookup', data: _asMap(body['message']));
    } on ApiException catch (e) {
      if (e.isNetworkError || e.isAuthError) rethrow;
      // 404/417 等：业务接口未就绪，走原生资源回退（不假装业务已接通）。
    }
    for (final doctype in ['Batch', 'Item']) {
      try {
        final body = await _getJson(
            '/api/resource/$doctype/${Uri.encodeComponent(trimmed)}');
        return LookupResult(source: doctype, data: _asMap(body['data']));
      } on ApiException catch (e) {
        if (e.isNetworkError || e.isAuthError) rethrow;
        // 404：该 doctype 下无此编码，继续试下一个。
      }
    }
    // TODO(联调核): Item 条码子表（Item Barcode）查询未接；扫到的是箱码/条码
    // 而非物料编码时此处查不到，须后端 pda_lookup 统一解析后才算接通。
    throw ApiException('未查到物料/批次：$trimmed',
        statusCode: 404);
  }

  /// 取服务端生成的标签原始指令（ESC/POS / TSPL / ZPL 字节的 base64）。
  ///
  /// 期望 message 含 raw_base64；缺失时抛错明示，绝不本地拼假标签。
  Future<({String rawBase64, String format})> fetchLabelRaw({
    required String code,
    required String size,
  }) async {
    final body = await _postJson(
      '/api/method/erpnext.panhub_warehouse.pda_api.label_raw',
      {
        'payload': {'batch_no': code, 'label_size': size},
      },
    );
    final msg = _asMap(body['message']);
    final raw = msg['raw_base64'];
    if (raw is! String || raw.isEmpty) {
      throw ApiException('label_raw 响应缺 raw_base64（后端未按契约实现）');
    }
    return (rawBase64: raw, format: '${msg['command_set'] ?? msg['format'] ?? 'unknown'}');
  }

  /// 提交一条 PDA 作业（离线队列重试也走这里）。
  ///
  /// [payload] 必须含 client_ref；服务端须按 client_ref 唯一去重，
  /// 重复提交返回 message={ok:true, duplicate:true}，本端视为成功出队。
  Future<Map<String, dynamic>> submitOperation(
      Map<String, dynamic> payload) async {
    final body = await _postJson(
      '/api/method/erpnext.panhub_warehouse.pda_api.pda_submit',
      payload,
    );
    return _asMap(body['message']);
  }

  /// 连续扫码批量提交：服务端逐条 client_ref 去重、逐条回报。
  /// 返回每条结果（ok/duplicate/error），调用方只把 ok 的出队。
  Future<List<Map<String, dynamic>>> submitBatch(
      List<Map<String, dynamic>> items) async {
    final body = await _postJson(
      '/api/method/erpnext.panhub_warehouse.pda_api.pda_submit_batch',
      {'items': items},
    );
    final msg = _asMap(body['message']);
    final results = msg['results'];
    if (results is List) {
      return results.map((e) => _asMap(e)).toList();
    }
    throw ApiException('pda_submit_batch 响应缺 results');
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    final resp = await _send(
        () => _http.get(_uri(path), headers: _headers()));
    return _decode(resp);
  }

  Future<Map<String, dynamic>> _postJson(
      String path, Map<String, dynamic> payload) async {
    final resp = await _send(() => _http.post(
          _uri(path),
          headers: _headers(json: true),
          body: jsonEncode(payload),
        ));
    return _decode(resp);
  }

  Future<http.Response> _send(Future<http.Response> Function() fn) async {
    try {
      return await fn().timeout(_timeout);
    } on ApiException {
      rethrow;
    } catch (e) {
      // SocketException / TimeoutException / ClientException 统一为网络错误。
      throw ApiException('网络不可达（${config.serverUrl}）：$e');
    }
  }

  Map<String, dynamic> _decode(http.Response resp) {
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      body = decoded is Map<String, dynamic> ? decoded : {'message': decoded};
    } catch (_) {
      body = {};
    }
    if (resp.statusCode >= 200 && resp.statusCode < 300) return body;
    throw ApiException(_errorText(resp, body), statusCode: resp.statusCode);
  }

  String _errorText(http.Response resp, [Map<String, dynamic>? body]) {
    final exc = body?['_server_messages'] ?? body?['exception'];
    if (exc != null) return '$exc';
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true).trim();
    return text.isEmpty ? 'HTTP ${resp.statusCode}' : text;
  }

  Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry('$k', v));
    }
    return {'value': value};
  }
}
