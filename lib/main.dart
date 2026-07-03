import 'package:flutter/material.dart';
import 'enrollment_screen.dart';

void main() {
  runApp(const VoiceExtractApp());
}

class VoiceExtractApp extends StatelessWidget {
  const VoiceExtractApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VoiceExtract',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFF0D0F12),
        colorScheme: ColorScheme.dark(
          primary: const Color(0xFF1D9E75),
          surface: const Color(0xFF0D0F12),
        ),
        useMaterial3: true,
      ),
      home: const EnrollmentScreen(),
    );
  }
}