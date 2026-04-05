import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'theme.dart';
import 'services/api_service.dart';
import 'services/chat_provider.dart';
import 'screens/chat_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const YincaoApp());
}

class YincaoApp extends StatelessWidget {
  const YincaoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final api = ApiService();
    return ChangeNotifierProvider(
      create: (_) => ChatProvider(api),
      child: MaterialApp(
        title: '阴曹地府',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const ChatScreen(),
      ),
    );
  }
}
