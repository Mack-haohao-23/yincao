import 'package:uuid/uuid.dart';

enum Sender { user, ai }

class Message {
  final String id;
  final Sender sender;
  String text;
  final DateTime createdAt;
  bool isEditing;
  double? loss;      // 训练 loss（如果这条被编辑并训练了）

  Message({
    String? id,
    required this.sender,
    required this.text,
    DateTime? createdAt,
    this.isEditing = false,
    this.loss,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  bool get isUser => sender == Sender.user;
  bool get isAI   => sender == Sender.ai;
}
