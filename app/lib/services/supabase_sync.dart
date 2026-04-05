import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'dart:convert';

const _supabaseUrl = 'https://xjfeiscsepgjgihqwtwc.supabase.co';
const _supabaseKey = 'sb_publishable_DpUBqJzHPEvjpxrKDwk3Cg_MaM_NyOG';
const _bucket      = 'model-weights';

class SupabaseSync {
  final _headers = {
    'apikey':        _supabaseKey,
    'Authorization': 'Bearer $_supabaseKey',
  };

  // ── 获取最新版本元数据 ────────────────────────────────────
  Future<Map<String, dynamic>?> getLatestVersion() async {
    final uri = Uri.parse(
      '$_supabaseUrl/rest/v1/model_versions'
      '?select=*&order=created_at.desc&limit=1',
    );
    final res = await http.get(uri, headers: _headers);
    if (res.statusCode != 200) return null;
    final list = jsonDecode(res.body) as List;
    return list.isNotEmpty ? list.first as Map<String, dynamic> : null;
  }

  // ── 下载最新 lm_head.bin ──────────────────────────────────
  Future<Uint8List?> downloadLmHead(String storagePath) async {
    final uri = Uri.parse(
      '$_supabaseUrl/storage/v1/object/$_bucket/$storagePath',
    );
    final res = await http.get(uri, headers: _headers);
    if (res.statusCode != 200) return null;
    return res.bodyBytes;
  }

  // ── 上传训练样本 ──────────────────────────────────────────
  Future<void> saveSample({
    required String userId,
    required String inputText,
    required String correctedOutput,
    required String baseVersion,
  }) async {
    final uri = Uri.parse('$_supabaseUrl/rest/v1/training_samples');
    await http.post(
      uri,
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id':           userId,
        'input_text':        inputText,
        'corrected_output':  correctedOutput,
        'base_version':      baseVersion,
      }),
    );
  }

  // ── 上传梯度 delta ────────────────────────────────────────
  Future<void> uploadDelta({
    required String   userId,
    required Uint8List deltaBytes,
    required String   baseVersion,
  }) async {
    // 1. 上传二进制到 Storage
    final storagePath = 'gradients/$baseVersion/$userId.bin';
    final uploadUri   = Uri.parse(
      '$_supabaseUrl/storage/v1/object/$_bucket/$storagePath',
    );
    await http.post(
      uploadUri,
      headers: {
        ..._headers,
        'Content-Type': 'application/octet-stream',
        'x-upsert': 'true',
      },
      body: deltaBytes,
    );

    // 2. 写数据库记录
    final dbUri = Uri.parse('$_supabaseUrl/rest/v1/gradient_uploads');
    await http.post(
      dbUri,
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id':      userId,
        'storage_path': storagePath,
        'base_version': baseVersion,
        'size_bytes':   deltaBytes.length,
      }),
    );
  }

  // ── 触发服务端联邦平均（调用 Python server 的 /fedavg）──
  // 如果有 Python server 才可用，纯 native 模式此接口可选
  Future<String> triggerFedAvg(String serverHost) async {
    try {
      final res = await http.post(
        Uri.parse('$serverHost/sync'),
      ).timeout(const Duration(seconds: 30));
      final data = jsonDecode(res.body);
      return data['message'] ?? 'ok';
    } catch (e) {
      return 'server unavailable (本地模式)';
    }
  }
}
