import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';

import 'result_screen.dart';
import 'scorer.dart';

void main() => runApp(const RocfApp());

const _store = FlutterSecureStorage();

class RocfApp extends StatelessWidget {
  const RocfApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ROCF 채점',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F6E56))),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F6E56), brightness: Brightness.dark),
        ),
        home: const Boot(),
      );
}

/// 저장된 API 키가 있으면 홈으로, 없으면 키 입력 화면으로
class Boot extends StatefulWidget {
  const Boot({super.key});
  @override
  State<Boot> createState() => _BootState();
}

class _BootState extends State<Boot> {
  bool loading = true;
  String? apiKey;

  @override
  void initState() {
    super.initState();
    _store.read(key: 'api_key').then((k) => setState(() {
          apiKey = k;
          loading = false;
        }));
  }

  Future<void> _save(String k) async {
    await _store.write(key: 'api_key', value: k); // 폰의 보안 저장소에만 저장 (앱 파일에는 들어 있지 않음)
    setState(() => apiKey = k);
  }

  Future<void> _clear() async {
    await _store.delete(key: 'api_key');
    setState(() => apiKey = null);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return apiKey == null ? KeyScreen(onSave: _save) : Home(apiKey: apiKey!, onClear: _clear);
  }
}

class KeyScreen extends StatefulWidget {
  const KeyScreen({super.key, required this.onSave});
  final Future<void> Function(String) onSave;
  @override
  State<KeyScreen> createState() => _KeyScreenState();
}

class _KeyScreenState extends State<KeyScreen> {
  final c = TextEditingController();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ROCF 채점')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Anthropic API 키를 입력하세요.\n키는 이 휴대폰의 보안 저장소에만 저장됩니다.'),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'API 키 (sk-ant-...)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              final k = c.text.trim();
              if (k.isNotEmpty) widget.onSave(k);
            },
            child: const Text('저장'),
          ),
        ]),
      );
}

class Home extends StatefulWidget {
  const Home({super.key, required this.apiKey, required this.onClear});
  final String apiKey;
  final VoidCallback onClear;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final picker = ImagePicker();
  Uint8List? bytes;
  String mediaType = 'image/jpeg';
  bool busy = false;

  Future<void> _pick(ImageSource src) async {
    // 긴 변 2000px, JPEG 85%로 줄여서 전송량과 비용을 낮춤
    final f = await picker.pickImage(source: src, maxWidth: 2000, maxHeight: 2000, imageQuality: 85);
    if (f == null) return;
    final b = await f.readAsBytes();
    setState(() {
      bytes = b;
      mediaType = f.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    });
  }

  Future<void> _score() async {
    setState(() => busy = true);
    try {
      final units = await scoreDrawing(widget.apiKey, bytes!, mediaType);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ResultScreen(units: units, image: bytes!)));
      if (mounted) setState(() => bytes = null);
    } on ScoreException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('ROCF 채점'),
          actions: [TextButton(onPressed: widget.onClear, child: const Text('키 변경'))],
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: busy ? null : () => _pick(ImageSource.camera), icon: const Icon(Icons.photo_camera), label: const Text('촬영'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: busy ? null : () => _pick(ImageSource.gallery), icon: const Icon(Icons.photo_library), label: const Text('사진 선택'))),
          ]),
          if (bytes != null) ...[
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(bytes!)),
            const SizedBox(height: 12),
            FilledButton(onPressed: busy ? null : _score, child: Text(busy ? '채점 중… (30초~1분)' : '채점 시작')),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text(
                '그림을 평평한 곳에 놓고 그림자가 지지 않게 위에서 촬영하세요.\n'
                '사진은 채점을 위해 Anthropic API로 전송됩니다. 대상자 이름이 사진에 보이지 않게 해주세요.',
                textAlign: TextAlign.center,
              ),
            ),
        ]),
      );
}
