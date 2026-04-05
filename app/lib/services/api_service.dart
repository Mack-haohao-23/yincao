import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class ApiService {
  static const _defaultHost = 'http://127.0.0.1:8765';
  static const _timeout = Duration(seconds: 60);
  static const _uuidKey = 'user_id';

  String _host = _defaultHost;

  ApiService() {
    _loadHost();
  }

  Future<void> _loadHost() async {
    final p = await SharedPreferences.getInstance();
    _host = p.getString('server_host') ?? _defaultHost;
  }

  Future<void> setHost(String host) async {
    _host = host;
    final p = await SharedPreferences.getInstance();
    await p.setString('server_host', host);
  }

  Future<String> get userId async {
    final p = await SharedPreferences.getInstance();
    if (!p.containsKey(_uuidKey)) {
      await p.setString(_uuidKey, const Uuid().v4());
    }
    return p.getString(_uuidKey)!;
  }

  Future<Map<String, dynamic>> status() async {
    final res = await http.get(Uri.parse('$_host/status')).timeout(_timeout);
    return jsonDecode(res.body);
  }

  Future<String> chat(String input) async {
    final uid = await userId;
    final res = await http.post(
      Uri.parse('$_host/chat'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'user_input': input, 'user_id': uid}),
    ).timeout(_timeout);

    if (res.statusCode != 200) throw Exception('服务器错误 ${res.statusCode}');
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    return data['reply'] as String;
  }

  Future<Map<String, dynamic>> train({
    required String userInput,
    required String correctedOutput,
  }) async {
    final uid = await userId;
    final res = await http.post(
      Uri.parse('$_host/train'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_input': userInput,
        'corrected_output': correctedOutput,
        'user_id': uid,
      }),
    ).timeout(const Duration(seconds: 120));

    if (res.statusCode != 200) throw Exception('训练失败 ${res.statusCode}');
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<Map<String, dynamic>> syncFromCloud() async {
    final res = await http.post(
      Uri.parse('$_host/sync'),
    ).timeout(const Duration(seconds: 60));
    return jsonDecode(utf8.decode(res.bodyBytes));
  }
}
