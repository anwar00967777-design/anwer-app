import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:webview_flutter/webview_flutter.dart';
// ✅ استيراد مكتبة الأندرويد المخصصة
import 'package:webview_flutter_android/webview_flutter_android.dart';

void main() => runApp(const AnwerNetApp());

class AnwerNetApp extends StatelessWidget {
  const AnwerNetApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ANWER NET',
      theme: ThemeData(brightness: Brightness.dark),
      home: const WebAppScreen(),
    );
  }
}

class WebAppScreen extends StatefulWidget {
  const WebAppScreen({super.key});
  @override
  State<WebAppScreen> createState() => _WebAppScreenState();
}

class _WebAppScreenState extends State<WebAppScreen> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0F172A))
      ..addJavaScriptChannel('MikroBridge', onMessageReceived: _handleJsMessage)
      ..loadFlutterAsset('assets/index.html');

    // ✅ حل مشكلة اختيار الملفات: استخدام AndroidWebViewController
    if (Platform.isAndroid) {
      final androidController = _controller.platform as AndroidWebViewController;
      androidController.setOnShowFileSelector(_androidFilePicker);
    }
  }

  // ✅ دالة اختيار الملفات المخصصة لأندرويد
  Future<List<String>> _androidFilePicker(FileSelectorParams params) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: params.mode == FileSelectorMode.openMultiple,
        withData: false,
      );
      if (result == null) return [];
      final uris = <String>[];
      for (final file in result.files) {
        if (file.path != null) {
          uris.add(Uri.file(file.path!).toString());
        }
      }
      return uris;
    } catch (e) {
      return [];
    }
  }

  Future<void> _handleJsMessage(JavaScriptMessage message) async {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(message.message) as Map<String, dynamic>;
    } catch (_) {
      _sendToJs({'success': false, 'message': 'رسالة غير صالحة'});
      return;
    }

    final action = data['action'];
    try {
      if (action == 'test_connection') {
        final res = await MikroTikApi.testConnection(
          ip: data['ip'], user: data['user'], pass: data['pass'],
        );
        _sendToJs(res);
      } else if (action == 'get_profiles') {
        final res = await MikroTikApi.getProfiles(
          ip: data['ip'], user: data['user'], pass: data['pass'],
          useHotspot: data['useHotspot'] == true,
        );
        _sendToJs(res);
      } else if (action == 'create_users') {
        final users = (data['users'] as List)
            .map((e) => Map<String, String>.from(e as Map)).toList();
        final res = await MikroTikApi.createUsers(
          ip: data['ip'], user: data['user'], pass: data['pass'],
          profile: data['profile'] ?? 'default',
          users: users,
          useHotspot: data['useHotspot'] == true,
        );
        _sendToJs(res);
      } else if (action == 'save_pdf') {
        final bytes = base64Decode((data['base64'] as String).split(',').last);
        await Printing.layoutPdf(
          name: data['filename'] ?? 'ANWER-NET-Cards',
          onLayout: (format) async => bytes,
        );
      } else {
        _sendToJs({'success': false, 'message': 'أمر غير معروف: $action'});
      }
    } catch (e) {
      _sendToJs({'success': false, 'message': e.toString()});
    }
  }

  void _sendToJs(Map<String, dynamic> payload) {
    _controller.runJavaScript('window.onRouterResponse(${jsonEncode(payload)});');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: SafeArea(child: WebViewWidget(controller: _controller)));
  }
}

// ... (باقي كود MikroTikApi و _RosConnection يبقى كما هو تماماً، لا حاجة لتغييره) ...
