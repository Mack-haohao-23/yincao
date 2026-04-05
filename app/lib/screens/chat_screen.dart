import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme.dart';
import '../models/message.dart';
import '../services/chat_provider.dart';
import '../widgets/message_bubble.dart';
import '../widgets/edit_dialog.dart';
import 'settings_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctrl   = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ChatProvider>().init();
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    await context.read<ChatProvider>().send(text);
    _scrollToBottom();
  }

  void _showEditDialog(Message msg) {
    showDialog(
      context: context,
      builder: (_) => EditTrainDialog(
        originalText: msg.text,
        onConfirm: (corrected) =>
            context.read<ChatProvider>().trainWithCorrection(
                  aiMsg: msg,
                  correctedText: corrected,
                ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatProvider>();
    if (chat.messages.isNotEmpty) _scrollToBottom();

    return Scaffold(
      backgroundColor: kBg,
      appBar: _buildAppBar(chat),
      body: Column(
        children: [
          if (chat.state == AppState.error) _buildErrorBanner(chat),
          Expanded(
            child: chat.messages.isEmpty
                ? _buildEmptyState()
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    itemCount: chat.messages.length,
                    itemBuilder: (_, i) => MessageBubble(
                      msg: chat.messages[i],
                      onLongPress: () => _showEditDialog(chat.messages[i]),
                    ),
                  ),
          ),
          if (chat.state == AppState.loading) _buildTypingIndicator(),
          _buildInputBar(),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(ChatProvider chat) {
    return AppBar(
      backgroundColor: kSurface,
      surfaceTintColor: Colors.transparent,
      title: Row(
        children: [
          // 头像
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF3DAB6B), Color(0xFF5CC98A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: Text('💬', style: TextStyle(fontSize: 18)),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Mag_',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kTextMain)),
              Text(
                chat.serverReady ? '在线 · ${chat.modelVersion}' : '初始化中...',
                style: const TextStyle(fontSize: 11, color: kTextSub),
              ),
            ],
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.cloud_sync_outlined, size: 22, color: kTextSub),
          tooltip: '同步最新模型',
          onPressed: () async {
            final msg = await chat.syncCloud();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(msg),
                  backgroundColor: kPrimary,
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              );
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.tune_outlined, size: 22, color: kTextSub),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          ),
        ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: kDivider),
      ),
    );
  }

  Widget _buildErrorBanner(ChatProvider chat) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: const Color(0xFFFFF0F0),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 16, color: Color(0xFFE05555)),
          const SizedBox(width: 8),
          Expanded(child: Text(chat.errorMsg,
              style: const TextStyle(fontSize: 12, color: Color(0xFFE05555)))),
          GestureDetector(
            onTap: chat.clearError,
            child: const Icon(Icons.close, size: 16, color: Color(0xFFE05555)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80, height: 80,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF3DAB6B), Color(0xFF5CC98A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: kPrimary.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: const Center(
              child: Text('💬', style: TextStyle(fontSize: 36)),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Mag_',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: kTextMain)),
          const SizedBox(height: 6),
          const Text('阴曹地府群的专属群训 AI',
              style: TextStyle(fontSize: 13, color: kTextSub)),
          const SizedBox(height: 4),
          Text('by mack_haohao',
              style: TextStyle(fontSize: 11, color: kTextSub.withOpacity(0.6))),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, bottom: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: kSurface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomRight: Radius.circular(20),
              bottomLeft: Radius.circular(4),
            ),
            border: Border.all(color: kDivider),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(0), const SizedBox(width: 4),
              _dot(150), const SizedBox(width: 4),
              _dot(300),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(int delayMs) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 600 + delayMs),
      builder: (_, v, __) => AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 7, height: 7,
        decoration: BoxDecoration(
          color: kPrimary.withOpacity(0.4 + v * 0.6),
          shape: BoxShape.circle,
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: kSurface,
        border: Border(top: BorderSide(color: kDivider)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                maxLines: null,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                style: const TextStyle(color: kTextMain, fontSize: 15),
                decoration: const InputDecoration(hintText: '发消息...'),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _send,
              child: Container(
                width: 42, height: 42,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF3DAB6B), Color(0xFF5CC98A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(21),
                  boxShadow: [
                    BoxShadow(
                      color: kPrimary.withOpacity(0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
