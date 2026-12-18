import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
          onProgress: (current, total) {
            _controller.runJavaScript('window.onCreateProgress($current, $total);');
          },
        );
        _sendToJs(res);
      } else if (action == 'save_pdf') {
        try {
          final base64String = data['base64'] as String;
          final bytes = base64Decode(base64String.split(',').last);
          final fileName = data['filename'] ?? 'ANWER-NET-Cards';

          String? outputFile = await FilePicker.platform.saveFile(
            dialogTitle: 'اختر مكان حفظ ملف PDF',
            fileName: '$fileName.pdf',
            type: FileType.custom,
            allowedExtensions: ['pdf'],
            bytes: bytes,
          );

          if (outputFile != null) {
            try {
              final file = File(outputFile);
              if (!await file.exists()) {
                await file.writeAsBytes(bytes);
              }
            } catch (_) {}

            _sendToJs({
              'success': true,
              'message': 'تم حفظ الملف بنجاح',
              'path': outputFile,
            });
          } else {
            _sendToJs({'success': false, 'message': 'تم إلغاء الحفظ'});
          }
        } catch (e) {
          _sendToJs({'success': false, 'message': 'خطأ في حفظ الملف: $e'});
        }
      } else if (action == 'open_pdf') {
        try {
          final path = data['path'] as String;
          final result = await OpenFilex.open(path);
          _sendToJs({
            'success': result.type == ResultType.done,
            'message': result.message ?? 'تم فتح الملف',
          });
        } catch (e) {
          _sendToJs({'success': false, 'message': 'تعذر فتح الملف: $e'});
        }
      } else if (action == 'pick_image') {
        try {
          final result = await FilePicker.platform.pickFiles(
            type: FileType.image,
            allowMultiple: false,
            withData: true,
          );
          if (result == null || result.files.isEmpty) {
            _sendToJs({'success': false, 'message': 'لم يتم اختيار صورة'});
          } else {
            final file = result.files.first;
            Uint8List? bytes = file.bytes;
            if (bytes == null && file.path != null) {
              bytes = await File(file.path!).readAsBytes();
            }
            if (bytes == null) {
              _sendToJs({'success': false, 'message': 'تعذر قراءة الصورة'});
            } else {
              final ext = (file.extension ?? 'png').toLowerCase();
              final mime = (ext == 'jpg' || ext == 'jpeg') ? 'image/jpeg' : 'image/png';
              _sendToJs({
                'success': true,
                'base64': base64Encode(bytes),
                'mime': mime,
              });
            }
          }
        } catch (e) {
          _sendToJs({'success': false, 'message': 'خطأ في اختيار الصورة: $e'});
        }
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

class MikroTikApi {
  static Future<Map<String, dynamic>> testConnection({
    required String ip, required String user, required String pass,
  }) async {
    _RosConnection? conn;
    try {
      conn = await _RosConnection.connect(ip, 8728, user, pass);
      await conn.sendCommand(['/system/identity/print']);
      return {'success': true, 'message': 'تم الاتصال بالراوتر بنجاح'};
    } catch (e) {
      return {'success': false, 'message': 'فشل الاتصال بالراوتر: $e'};
    } finally {
      await conn?.close();
    }
  }

  static Future<Map<String, dynamic>> getProfiles({
    required String ip, required String user, required String pass,
    bool useHotspot = false,
  }) async {
    _RosConnection? conn;
    try {
      conn = await _RosConnection.connect(ip, 8728, user, pass);
      final List<String> paths = useHotspot
          ? ['/ip/hotspot/user/profile/print']
          : [
              '/tool/user-manager/profile/print',
              '/user-manager/profile/print',
            ];

      List<List<String>> res = [];
      String usedPath = '';
      bool foundData = false;

      for (final path in paths) {
        res = await conn.sendCommand([path]);
        final hasData = res.any((s) => s.isNotEmpty && s.first == '!re');
        if (hasData) {
          usedPath = path;
          foundData = true;
          break;
        }
        usedPath = path;
      }

      final profiles = <String>[];
      for (final s in res) {
        if (s.isNotEmpty && s.first == '!re') {
          for (final w in s) {
            if (w.startsWith('=name=')) {
              final n = w.substring(6);
              if (n.isNotEmpty && !profiles.contains(n)) profiles.add(n);
            }
          }
        }
      }

      return {
        'success': true,
        'profiles': profiles,
        'message': foundData
            ? 'تم جلب ${profiles.length} باقة'
            : 'تم الاتصال بالراوتر ولكن لا توجد باقات في المسار: $usedPath',
      };
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    } finally {
      await conn?.close();
    }
  }

  // ✅ دالة محدثة لإنشاء المستخدمين متوافقة مع RouterOS 6.49.24
  static Future<Map<String, dynamic>> createUsers({
    required String ip, required String user, required String pass,
    required String profile, required List<Map<String, String>> users,
    bool useHotspot = false,
    void Function(int current, int total)? onProgress,
  }) async {
    _RosConnection? conn;
    try {
      conn = await _RosConnection.connect(ip, 8728, user, pass);

      int ok = 0;
      String lastError = '';
      final total = users.length;

      // كشف اسم العميل (customer) في User Manager
      String customerName = 'admin';
      if (!useHotspot) {
        try {
          final custRes = await conn.sendCommand(['/tool/user-manager/customer/print']);
          for (final s in custRes) {
            if (s.isNotEmpty && s.first == '!re') {
              for (final w in s) {
                if (w.startsWith('=name=')) {
                  customerName = w.substring(6);
                  break;
                }
              }
              if (customerName.isNotEmpty) break;
            }
          }
        } catch (_) {}
        if (customerName.isEmpty) customerName = 'admin';
      }

      for (int i = 0; i < total; i++) {
        final u = users[i];

        if (useHotspot) {
          final words = <String>[
            '/ip/hotspot/user/add',
            '=name=${u['user']}',
            '=password=${u['pass']}',
            if (profile.isNotEmpty) '=profile=$profile',
          ];
          final res = await conn.sendCommand(words);
          bool trapped = false;
          for (final s in res) {
            if (s.isNotEmpty && s.first == '!trap') {
              trapped = true;
              final msg = s.where((w) => w.startsWith('=message='))
                  .map((w) => w.substring(9)).join(' ');
              if (msg.isNotEmpty) lastError = msg;
            }
          }
          if (!trapped) ok++;
        } else {
          // الخطوة 1: إنشاء المستخدم بالمعاملات الصحيحة لـ RouterOS v6
          final addWords = <String>[
            '/tool/user-manager/user/add',
            '=customer=$customerName',
            '=username=${u['user']}',
            '=password=${u['pass']}',
            '=shared-users=1',
            '=disabled=no',
          ];
          final addRes = await conn.sendCommand(addWords);
          bool trapped = false;
          for (final s in addRes) {
            if (s.isNotEmpty && s.first == '!trap') {
              trapped = true;
              final msg = s.where((w) => w.startsWith('=message='))
                  .map((w) => w.substring(9)).join(' ');
              if (msg.isNotEmpty) lastError = msg;
            }
          }

          if (!trapped) {
            ok++;
            // الخطوة 2: تعيين الباقة للمستخدم بأمر منفصل
            if (profile.isNotEmpty) {
              try {
                await conn.sendCommand([
                  '/tool/user-manager/user/create-and-activate-profile',
                  '=customer=$customerName',
                  '=profile=$profile',
                  '=numbers=${u['user']}',
                ]);
              } catch (_) {
                // نتجاهل فشل تعيين الباقة، المستخدم على الأقل تم إنشاؤه
              }
            }
          }
        }

        onProgress?.call(i + 1, total);
      }

      if (ok == 0 && lastError.isNotEmpty) {
        return {'success': false, 'message': 'فشل الإنشاء: $lastError'};
      }
      return {'success': true, 'message': 'تم إنشاء $ok كرت بنجاح في الراوتر'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    } finally {
      await conn?.close();
    }
  }
}

class _RosConnection {
  final Socket _socket;
  final List<int> _buffer = [];
  Completer<void>? _waiter;
  late final StreamSubscription<Uint8List> _sub;

  _RosConnection(this._socket) {
    _sub = _socket.listen((data) {
      _buffer.addAll(data);
      if (_waiter != null && !_waiter!.isCompleted) _waiter!.complete();
    }, onError: (e) {
      if (_waiter != null && !_waiter!.isCompleted) _waiter!.completeError(e);
    });
  }

  static Future<_RosConnection> connect(String ip, int port, String user, String pass) async {
    final socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 8));
    final conn = _RosConnection(socket);

    final first = await conn.sendCommand(['/login', '=name=$user', '=password=$pass']);
    String challenge = '';
    bool needChallenge = false;
    for (final s in first) {
      for (final w in s) {
        if (w.startsWith('=ret=')) { challenge = w.substring(5); needChallenge = true; }
      }
      if (s.isNotEmpty && s.first == '!trap') {
        throw Exception('اسم المستخدم أو كلمة المرور غير صحيحة');
      }
    }

    if (needChallenge) {
      final challengeBytes = _hexToBytes(challenge);
      final digest = md5.convert([...utf8.encode(pass), ...challengeBytes]).bytes;
      final response = '00${digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
      final second = await conn.sendCommand(['/login', '=name=$user', '=response=$response']);
      for (final s in second) {
        if (s.isNotEmpty && s.first == '!trap') {
          throw Exception('اسم المستخدم أو كلمة المرور غير صحيحة');
        }
      }
    }
    return conn;
  }

  Future<List<List<String>>> sendCommand(List<String> words) async {
    for (final w in words) _writeWord(w);
    _socket.add([0]);
    await _socket.flush();
    final sentences = <List<String>>[];
    while (true) {
      final sentence = await _readSentence();
      sentences.add(sentence);
      if (sentence.isNotEmpty && (sentence.first == '!done' || sentence.first == '!fatal')) break;
    }
    return sentences;
  }

  void _writeWord(String word) {
    final bytes = utf8.encode(word);
    _socket.add(_encodeLen(bytes.length));
    _socket.add(bytes);
  }

  List<int> _encodeLen(int len) {
    if (len < 0x80) return [len];
    if (len < 0x4000) return [(len >> 8) | 0x80, len & 0xFF];
    if (len < 0x200000) return [(len >> 16) | 0xC0, (len >> 8) & 0xFF, len & 0xFF];
    return [(len >> 24) | 0xE0, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF];
  }

  Future<List<String>> _readSentence() async {
    final words = <String>[];
    while (true) {
      final len = await _readLen();
      if (len == 0) break;
      final bytes = await _readBytes(len);
      words.add(utf8.decode(bytes, allowMalformed: true));
    }
    return words;
  }

  Future<int> _readLen() async {
    final first = (await _readBytes(1))[0];
    if ((first & 0x80) == 0) return first;
    if ((first & 0xC0) == 0x80) {
      final b = await _readBytes(1);
      return ((first & ~0xC0) << 8) + b[0];
    }
    if ((first & 0xE0) == 0xC0) {
      final b = await _readBytes(2);
      return ((first & ~0xE0) << 16) + (b[0] << 8) + b[1];
    }
    final b = await _readBytes(3);
    return ((first & ~0xF0) << 24) + (b[0] << 16) + (b[1] << 8) + b[2];
  }

  Future<Uint8List> _readBytes(int count) async {
    while (_buffer.length < count) {
      _waiter = Completer<void>();
      await _waiter!.future;
      _waiter = null;
    }
    final out = Uint8List.fromList(_buffer.sublist(0, count));
    _buffer.removeRange(0, count);
    return out;
  }

  static List<int> _hexToBytes(String hex) {
    final out = <int>[];
    for (int i = 0; i < hex.length; i += 2) {
      out.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return out;
  }

  Future<void> close() async {
    await _sub.cancel();
    await _socket.close();
  }
}
