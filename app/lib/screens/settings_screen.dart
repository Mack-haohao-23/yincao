import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import '../services/api_service.dart';
import '../services/chat_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _hostCtrl = TextEditingController();
  String _userId = '...';
  String _version = '...';
  bool _testing = false;
  String? _testResult;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final uid = await ApiService().userId;
    final chat = context.read<ChatProvider>();
    setState(() {
      _hostCtrl.text = p.getString('server_host') ?? 'http://127.0.0.1:8765';
      _userId = uid;
      _version = chat.modelVersion;
    });
  }

  Future<void> _testConnection() async {
    setState(() { _testing = true; _testResult = null; });
    try {
      final api = ApiService();
      await api.setHost(_hostCtrl.text.trim());
      final status = await api.status();
      setState(() => _testResult = '✅ 连接成功！版本: ${status['version']}');
    } catch (e) {
      setState(() => _testResult = '❌ 连接失败: $e');
    } finally {
      setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kSurface,
        title: const Text('设置', style: TextStyle(color: kTextMain, fontSize: 17, fontWeight: FontWeight.w600)),
        iconTheme: const IconThemeData(color: kTextMain),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: kDivider),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _card('服务器', Icons.wifi_outlined, [
            Text('默认本机运行 · 安卓填同局域网 PC 的 IP',
                style: TextStyle(color: kTextSub, fontSize: 12)),
            const SizedBox(height: 10),
            TextField(
              controller: _hostCtrl,
              style: const TextStyle(color: kTextMain, fontSize: 14),
              decoration: const InputDecoration(
                labelText: '服务器地址',
                labelStyle: TextStyle(color: kTextSub, fontSize: 13),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              _btn('测试连接', _testing ? null : _testConnection),
              const SizedBox(width: 8),
              _btn('保存', () async {
                await ApiService().setHost(_hostCtrl.text.trim());
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: const Text('已保存'),
                      backgroundColor: kPrimary,
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
              }),
            ]),
            if (_testResult != null) ...[
              const SizedBox(height: 8),
              Text(_testResult!, style: TextStyle(
                fontSize: 12,
                color: _testResult!.startsWith('✅') ? kPrimary : Colors.red,
              )),
            ],
          ]),
          const SizedBox(height: 12),
          _card('关于', Icons.info_outline, [
            _row('用户 ID', _userId),
            _row('模型版本', _version),
            _row('创造者', 'mack_haohao'),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kPrimary.withOpacity(0.07),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                '💡 长按任意 AI 回复即可纠正\n纠正后自动本地训练并上传贡献',
                style: TextStyle(color: kTextMain, fontSize: 12, height: 1.6),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _card(String title, IconData icon, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kDivider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 16, color: kPrimary),
            const SizedBox(width: 6),
            Text(title, style: const TextStyle(
                color: kTextMain, fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Text(label, style: const TextStyle(color: kTextSub, fontSize: 12)),
        const SizedBox(width: 8),
        Expanded(child: Text(value,
            style: const TextStyle(color: kTextMain, fontSize: 12),
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right)),
      ]),
    );
  }

  Widget _btn(String label, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: onTap != null ? kPrimary : kTextSub.withOpacity(0.2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(label, style: TextStyle(
          color: onTap != null ? Colors.white : kTextSub,
          fontSize: 13, fontWeight: FontWeight.w600,
        )),
      ),
    );
  }
}
