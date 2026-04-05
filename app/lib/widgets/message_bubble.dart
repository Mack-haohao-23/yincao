import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../models/message.dart';
import '../theme.dart';

class MessageBubble extends StatelessWidget {
  final Message msg;
  final VoidCallback? onLongPress;

  const MessageBubble({super.key, required this.msg, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final isUser = msg.isUser;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: (!isUser) ? onLongPress : null,
        child: Container(
          margin: EdgeInsets.only(
            top: 3, bottom: 3,
            left: isUser ? 64 : 14,
            right: isUser ? 14 : 64,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isUser ? kBubbleUser : kBubbleAI,
            borderRadius: BorderRadius.only(
              topLeft:     const Radius.circular(20),
              topRight:    const Radius.circular(20),
              bottomLeft:  Radius.circular(isUser ? 20 : 4),
              bottomRight: Radius.circular(isUser ? 4 : 20),
            ),
            border: isUser ? null : Border.all(color: kDivider, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.06),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 顶部标签行
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 18, height: 18,
                    decoration: BoxDecoration(
                      color: isUser
                          ? Colors.white.withOpacity(0.25)
                          : kAccent.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        isUser ? '你' : 'M',
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                          color: isUser ? Colors.white : kPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isUser ? '你' : 'Mag_',
                    style: TextStyle(
                      fontSize: 11,
                      color: isUser
                          ? Colors.white.withOpacity(0.85)
                          : kTextSub,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!isUser) ...[
                    const SizedBox(width: 6),
                    Text(
                      '长按可纠正',
                      style: TextStyle(
                        fontSize: 10,
                        color: kTextSub.withOpacity(0.6),
                      ),
                    ),
                  ],
                  if (!isUser && msg.loss != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: kPrimary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '已训练 ✓',
                        style: TextStyle(fontSize: 9, color: kPrimary),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),

              // ── 消息内容：AI 用 Markdown，用户用纯文本 ──
              isUser
                  ? Text(
                      msg.text,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        height: 1.5,
                      ),
                    )
                  : MarkdownBody(
                      data: msg.text,
                      selectable: true,
                      styleSheet: MarkdownStyleSheet(
                        p: const TextStyle(
                          color: kTextMain, fontSize: 14.5, height: 1.55),
                        strong: const TextStyle(
                          color: kTextMain, fontWeight: FontWeight.w700),
                        em: const TextStyle(
                          color: kTextMain, fontStyle: FontStyle.italic),
                        code: TextStyle(
                          backgroundColor: kCard,
                          color: kPrimary,
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                        codeblockDecoration: BoxDecoration(
                          color: kCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: kDivider),
                        ),
                        blockquoteDecoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: kPrimary, width: 3),
                          ),
                          color: kPrimary.withOpacity(0.05),
                        ),
                        blockquote: const TextStyle(color: kTextSub, fontSize: 14),
                        h1: const TextStyle(
                          color: kTextMain, fontSize: 18, fontWeight: FontWeight.w700),
                        h2: const TextStyle(
                          color: kTextMain, fontSize: 16, fontWeight: FontWeight.w700),
                        h3: const TextStyle(
                          color: kTextMain, fontSize: 15, fontWeight: FontWeight.w600),
                        listBullet: const TextStyle(color: kPrimary),
                        tableHead: const TextStyle(
                          color: kTextMain, fontWeight: FontWeight.w600),
                        tableBody: const TextStyle(color: kTextMain),
                        tableBorder: TableBorder.all(color: kDivider),
                        tableHeadAlign: TextAlign.left,
                        horizontalRuleDecoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: kDivider, width: 1)),
                        ),
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
