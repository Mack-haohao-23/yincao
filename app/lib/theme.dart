import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// ins 风浅绿配色
const Color kBg         = Color(0xFFF5FAF6);   // 极浅绿白背景
const Color kSurface    = Color(0xFFFFFFFF);   // 纯白卡片
const Color kCard       = Color(0xFFF0F7F1);   // 浅绿卡片
const Color kPrimary    = Color(0xFF3DAB6B);   // ins感中绿
const Color kAccent     = Color(0xFF5CC98A);   // 亮绿强调
const Color kTextMain   = Color(0xFF1A2E22);   // 深墨绿文字
const Color kTextSub    = Color(0xFF7FA98B);   // 灰绿辅助文字
const Color kBubbleUser = Color(0xFF3DAB6B);   // 用户气泡（品牌绿）
const Color kBubbleAI   = Color(0xFFFFFFFF);   // AI气泡（纯白）
const Color kDivider    = Color(0xFFDDEEE2);   // 浅绿分割线

ThemeData buildTheme() {
  return ThemeData(
    brightness: Brightness.light,
    scaffoldBackgroundColor: kBg,
    colorScheme: const ColorScheme.light(
      background: kBg,
      surface: kSurface,
      primary: kPrimary,
      secondary: kAccent,
      onBackground: kTextMain,
      onSurface: kTextMain,
      onPrimary: Colors.white,
    ),
    textTheme: GoogleFonts.notoSansSCTextTheme(
      const TextTheme(
        bodyLarge:  TextStyle(color: kTextMain, fontSize: 15),
        bodyMedium: TextStyle(color: kTextMain, fontSize: 14),
        bodySmall:  TextStyle(color: kTextSub,  fontSize: 12),
        titleLarge: TextStyle(color: kTextMain, fontSize: 18, fontWeight: FontWeight.bold),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: kSurface,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      shadowColor: kDivider,
      titleTextStyle: GoogleFonts.notoSansSC(
        color: kTextMain,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      iconTheme: const IconThemeData(color: kTextMain),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kCard,
      hintStyle: TextStyle(color: kTextSub),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: kPrimary, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: kPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      ),
    ),
    dividerColor: kDivider,
  );
}
