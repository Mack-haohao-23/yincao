import 'package:flutter/material.dart';
import '../theme.dart';

class EditTrainDialog extends StatefulWidget {
  final String originalText;
  final Future<void> Function(String corrected) onConfirm;

  const EditTrainDialog({
    super.key,
    required this.originalText,
    required this.onConfirm,
  });

  @override
  State<EditTrainDialog> createState() => _EditTrainDialogState();
}

class _EditTrainDialogState extends State<EditTrainDialog> {
  late TextEditingController _ctrl;
  bool _training = false;
  String? _result;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.originalText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_ctrl.text.trim().isEmpty) return;
    setState(() => _training = true);
    try {
      await widget.onConfirm(_ctrl.text.trim());
      setState(() => _result = '✅ 训练完成，已提交到群模型');
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() { _training = false; _result = '❌ 失败: $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: kSurface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 顶部
            Row(children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(
                  color: kPrimary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Center(child: Text('✏️', style: TextStyle(fontSize: 18))),
              ),
              const SizedBox(width: 10),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('纠正回答', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kTextMain)),
                  Text('提交后参与群模型训练', style: TextStyle(fontSize: 11, color: kTextSub)),
                ],
              ),
            ]),
            const SizedBox(height: 16),
            // 输入框
            TextField(
              controller: _ctrl,
              maxLines: 5,
              style: const TextStyle(color: kTextMain, fontSize: 14),
              decoration: InputDecoration(
                hintText: '输入正确的回答...',
                fillColor: kCard,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: kPrimary, width: 1.5),
                ),
              ),
            ),
            if (_result != null) ...[
              const SizedBox(height: 10),
              Text(_result!, style: TextStyle(
                fontSize: 12,
                color: _result!.startsWith('✅') ? kPrimary : Colors.red,
              )),
            ],
            const SizedBox(height: 16),
            // 按钮行
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _training ? null : () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kTextSub,
                    side: const BorderSide(color: kDivider),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: _training ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: _training
                      ? const SizedBox(width: 16, height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('提交训练', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
