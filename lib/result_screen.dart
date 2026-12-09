import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'scorer.dart';

// 채점용 색상 도형의 단위별 색 (1~18번)
const _cols = <Color>[
  Color(0xFFE3B01E), Color(0xFF17877A), Color(0xFF3B5BA5), Color(0xFFBFC3EE), Color(0xFFFFB3C7),
  Color(0xFFE21F1F), Color(0xFF808080), Color(0xFFE21F1F), Color(0xFFE3B01E), Color(0xFFE21F1F),
  Color(0xFFE21F1F), Color(0xFFE21F1F), Color(0xFF9B59B6), Color(0xFFE3B01E), Color(0xFF1A1A1A),
  Color(0xFFB5D61A), Color(0xFF8B1A24), Color(0xFFE3B01E),
];
const _accLabel = {'correct': '정확', 'distorted': '왜곡', 'absent': '없음'};
const _plLabel = {'proper': '적절', 'poor': '부적절'};

String fmt(num n) {
  final v = (n * 10).round() / 10;
  return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.units, required this.image});
  final List<Unit> units;
  final Uint8List image;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  int cur = 0;
  Size? size;

  List<Unit> get u => widget.units;
  double get total => u.fold(0.0, (s, e) => s + e.score);

  @override
  void initState() {
    super.initState();
    final first = u.indexWhere((e) => e.low);
    cur = first < 0 ? 0 : first; // 확인이 필요한 첫 단위부터 보여줌
    decodeImageFromList(widget.image).then((im) {
      if (mounted) setState(() => size = Size(im.width.toDouble(), im.height.toDouble()));
    });
  }

  void _edit({String? acc, String? pl}) => setState(() {
        final x = u[cur];
        if (acc != null) x.acc = acc;
        x.pl = x.acc == 'absent' ? null : (pl ?? x.pl ?? 'proper');
      });

  Future<void> _copy() async {
    final b = StringBuffer('ROCF 채점 결과 (AI 보조, 검사자 확인 필요)\n총점: ${fmt(total)} / 36\n');
    for (final x in u) {
      b.writeln('${x.n}. ${x.name}: ${_accLabel[x.acc]}'
          '${x.pl == null ? '' : ' / ${_plLabel[x.pl]}'} → ${fmt(x.score)}점'
          '${x.edited ? ' (수정됨, AI ${fmt(x.aiScore)}점)' : ''}');
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('결과를 복사했습니다')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final x = u[cur];
    final pending = u.where((e) => e.low).length;
    final edited = u.where((e) => e.edited).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('채점 결과'),
        actions: [
          IconButton(onPressed: _copy, icon: const Icon(Icons.copy), tooltip: '결과 복사'),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: fmt(total), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                TextSpan(text: ' / 36', style: TextStyle(color: cs.onSurfaceVariant)),
              ])),
            ),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (size != null) _figure(x),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            '${x.acc == 'absent' ? '이 단위는 없음으로 판정되어 표시할 영역이 없습니다. ' : '빨간 박스가 선택한 단위입니다. '}'
            '노란 칸은 신뢰도 70% 미만 $pending개, 파란 점은 수정한 단위 $edited개입니다.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ),
        _chips(cs),
        const SizedBox(height: 10),
        _detail(x, cs),
        const SizedBox(height: 12),
        Text('AI 보조 채점 결과입니다. 최종 점수는 검사자가 확정하세요.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 80),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => setState(() => cur = (cur + 17) % 18), child: const Text('이전'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => setState(() => cur = (cur + 1) % 18), child: const Text('다음'))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('새 그림'))),
          ]),
        ),
      ),
    );
  }

  Widget _figure(Unit x) {
    final b = x.bbox;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: size!.width / size!.height,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          return Stack(children: [
            Positioned.fill(child: Image.memory(widget.image, fit: BoxFit.fill)),
            if (b != null) ...[
              Positioned(
                left: b[0] * w, top: b[1] * h, width: b[2] * w, height: b[3] * h,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFE03131), width: 2.5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Positioned(
                left: (b[0] * w).clamp(0.0, w - 56), top: (b[1] * h - 22).clamp(0.0, h),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xFFE03131), borderRadius: BorderRadius.circular(4)),
                  child: Text('단위 ${x.n}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
            ],
          ]);
        }),
      ),
    );
  }

  Widget _chips(ColorScheme cs) => GridView.count(
        crossAxisCount: 6,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1.15,
        children: [
          for (var i = 0; i < u.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => cur = i),
              child: Stack(children: [
                Container(
                  decoration: BoxDecoration(
                    color: u[i].low ? const Color(0xFFFFF3CD) : cs.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: i == cur ? cs.primary : cs.outlineVariant, width: i == cur ? 2 : 0.5),
                  ),
                  child: Center(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 12, height: 12,
                        decoration: BoxDecoration(color: _cols[i], shape: BoxShape.circle, border: Border.all(color: Colors.black38, width: 0.5)),
                      ),
                      const SizedBox(width: 4),
                      Text('${u[i].n}',
                          style: TextStyle(fontWeight: FontWeight.w600, color: u[i].low ? const Color(0xFF7A5A00) : cs.onSurface)),
                    ]),
                  ),
                ),
                if (u[i].edited)
                  Positioned(top: 3, right: 3, child: Container(width: 6, height: 6, decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle))),
              ]),
            ),
        ],
      );

  Widget _detail(Unit x, ColorScheme cs) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 14, height: 14, decoration: BoxDecoration(color: _cols[x.n - 1], shape: BoxShape.circle, border: Border.all(color: Colors.black38, width: 0.5))),
              const SizedBox(width: 8),
              Expanded(child: Text('${x.n}. ${x.name}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: x.low ? const Color(0xFFFFF3CD) : const Color(0xFFE3F3E8), borderRadius: BorderRadius.circular(99)),
                child: Text('신뢰도 ${(x.conf * 100).round()}%',
                    style: TextStyle(fontSize: 12, color: x.low ? const Color(0xFF7A5A00) : const Color(0xFF1D6B3A))),
              ),
            ]),
            const SizedBox(height: 6),
            Text('AI 근거: ${x.reason}', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            const SizedBox(height: 12),
            Text('정확도', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'correct', label: Text('정확')),
                  ButtonSegment(value: 'distorted', label: Text('왜곡')),
                  ButtonSegment(value: 'absent', label: Text('없음')),
                ],
                selected: {x.acc},
                onSelectionChanged: (s) => _edit(acc: s.first),
              ),
            ),
            if (x.acc != 'absent') ...[
              const SizedBox(height: 12),
              Text('위치', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'proper', label: Text('적절')),
                    ButtonSegment(value: 'poor', label: Text('부적절')),
                  ],
                  selected: {x.pl ?? 'proper'},
                  onSelectionChanged: (s) => _edit(pl: s.first),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Text('단위 점수 ', style: TextStyle(color: cs.onSurfaceVariant)),
              Text(fmt(x.score), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              Text(' / 2', style: TextStyle(color: cs.onSurfaceVariant)),
              const Spacer(),
              if (x.edited)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(99)),
                  child: Text('수정됨 · AI ${fmt(x.aiScore)}점', style: TextStyle(fontSize: 12, color: cs.onPrimaryContainer)),
                ),
            ]),
          ]),
        ),
      );
}
