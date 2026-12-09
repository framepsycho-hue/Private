import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// 사용 가능한 모델명으로 바꾸세요
const kModel = 'claude-sonnet-5-5';

const unitNames = <int, List<String>>{
  1: ['왼쪽 바깥 십자', '직사각형 바깥 왼쪽 위의 십자와, 직사각형 왼쪽 변으로 이어지는 짧은 수평 연결선'],
  2: ['큰 직사각형', '네 변이 닫힌 큰 직사각형. 가로가 세로보다 긺'],
  3: ['대각선 십자', '직사각형의 네 모서리를 잇는 두 대각선(X)'],
  4: ['수평 중앙선', '직사각형을 좌우로 가로지르는 수평 중앙선'],
  5: ['수직 중앙선', '직사각형을 상하로 가로지르는 수직 중앙선'],
  6: ['왼쪽 작은 직사각형', '직사각형 안 왼쪽의 작은 직사각형과 그 안의 X(대각선 2개)'],
  7: ['6번 위 짧은 선분', '6번 직사각형 바로 위의 짧은 수평 선분'],
  8: ['평행선 4개', '직사각형 안 왼쪽 위의 평행한 수평선 4개. 개수가 정확해야 함'],
  9: ['위쪽 삼각형', '직사각형 위쪽 오른쪽 모서리 위의 삼각형(수직선 + 빗변)'],
  10: ['작은 수직선', '직사각형 안 오른쪽 위 영역의 짧은 수직선'],
  11: ['원과 점 3개', '오른쪽 위 영역의 원과 그 안의 점 3개. 점 개수가 정확해야 함'],
  12: ['평행선 5개', '오른쪽 아래 영역에서 대각선과 교차하는 평행선 5개. 개수가 정확해야 함'],
  13: ['오른쪽 삼각형 두 변', '직사각형 오른쪽에 붙은 삼각형의 위·아래 두 변이 꼭짓점에서 만남'],
  14: ['마름모', '삼각형 꼭짓점에 붙은 마름모'],
  15: ['삼각형 안 수직선', '오른쪽 삼각형 안의 수직선. 직사각형 오른쪽 변과 평행'],
  16: ['삼각형 안 수평선', '오른쪽 삼각형 안의 수평선. 수평 중앙선의 연장'],
  17: ['아래 십자', '직사각형 아래로 내려오는 수직선, 오른쪽으로 이어지는 수평선, 끝의 작은 십자'],
  18: ['왼쪽 아래 사각형', '직사각형 왼쪽 아래에 붙은 사각형과 그 안의 대각선'],
};

double unitScore(String acc, String? pl) {
  if (acc == 'absent') return 0;
  switch ('$acc,$pl') {
    case 'correct,proper':
      return 2;
    case 'correct,poor':
      return 1;
    case 'distorted,proper':
      return 1;
    case 'distorted,poor':
      return 0.5;
  }
  return 0;
}

class Unit {
  Unit({
    required this.n,
    required this.name,
    required this.acc,
    required this.pl,
    required this.conf,
    required this.bbox,
    required this.reason,
  })  : aiAcc = acc,
        aiPl = pl;

  final int n;
  final String name;
  String acc; // correct / distorted / absent
  String? pl; // proper / poor / null
  final double conf;
  final List<double>? bbox; // [x, y, w, h] 0~1
  final String reason;
  final String aiAcc;
  final String? aiPl;

  double get score => unitScore(acc, pl);
  double get aiScore => unitScore(aiAcc, aiPl);
  bool get edited => acc != aiAcc || pl != aiPl;
  bool get low => conf < 0.7;
}

class ScoreException implements Exception {
  ScoreException(this.message);
  final String message;
  @override
  String toString() => message;
}

String get _system {
  final defs = unitNames.entries.map((e) => '${e.key}. ${e.value[0]}: ${e.value[1]}').join('\n');
  return '''당신은 Rey-Osterrieth 복합도형검사(ROCF) Taylor 방식의 채점 보조자입니다.
피검자 그림에서 18개 단위를 각각 판정하세요. 최종 점수는 계산하지 마세요.

[18개 단위]
$defs

[판정 기준]
accuracy: correct(형태·개수까지 정확) / distorted(왜곡·불완전하나 알아볼 수 있음) / absent(없거나 알아볼 수 없음)
placement: proper(있어야 할 위치) / poor(위치 오류). absent이면 null

[규칙]
1. 단위마다 표준 도형과 비교하고, 다른 요소와의 상대 위치로 placement를 판단하세요.
2. 겹쳐서 판단이 어려우면 가장 가능성 높은 쪽으로 판정하고 confidence를 0.6 이하로 낮추세요.
3. 확신이 낮을수록 confidence를 낮게 쓰세요. 과대평가하지 마세요.
4. 지우거나 덧그린 흔적은 최종 남은 선을 기준으로 하세요.
5. 크기와 비율의 차이는 감점 사유가 아닙니다. 형태, 개수, 위치만 보세요.
6. bbox는 [x,y,w,h] (0~1 정규화), absent이면 null. reason은 한국어 한 문장(120자 이내).
7. 반드시 report_units 도구로만 답하세요.''';
}

final _tool = {
  'name': 'report_units',
  'description': '18개 단위의 판정 결과를 보고합니다.',
  'input_schema': {
    'type': 'object',
    'required': ['units'],
    'properties': {
      'units': {
        'type': 'array',
        'minItems': 18,
        'maxItems': 18,
        'items': {
          'type': 'object',
          'required': ['unit', 'accuracy', 'placement', 'confidence', 'bbox', 'reason'],
          'properties': {
            'unit': {'type': 'integer', 'minimum': 1, 'maximum': 18},
            'accuracy': {'type': 'string', 'enum': ['correct', 'distorted', 'absent']},
            'placement': {'type': ['string', 'null'], 'enum': ['proper', 'poor', null]},
            'confidence': {'type': 'number', 'minimum': 0, 'maximum': 1},
            'bbox': {
              'type': ['array', 'null'],
              'items': {'type': 'number'},
              'minItems': 4,
              'maxItems': 4
            },
            'reason': {'type': 'string', 'maxLength': 120},
          },
        },
      },
    },
  },
};

/// 그림 1장을 Anthropic API로 보내 18개 단위 판정을 받는다
Future<List<Unit>> scoreDrawing(String apiKey, Uint8List bytes, String mediaType) async {
  http.Response res;
  try {
    res = await http
        .post(
          Uri.parse('https://api.anthropic.com/v1/messages'),
          headers: {
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'model': kModel,
            'max_tokens': 3000,
            'system': _system,
            'tools': [_tool],
            'tool_choice': {'type': 'tool', 'name': 'report_units'},
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': '피검자 그림의 18개 단위를 판정하세요.'},
                  {
                    'type': 'image',
                    'source': {'type': 'base64', 'media_type': mediaType, 'data': base64Encode(bytes)},
                  },
                ],
              }
            ],
          }),
        )
        .timeout(const Duration(seconds: 120));
  } catch (_) {
    throw ScoreException('서버에 연결할 수 없습니다. 인터넷 연결을 확인하세요.');
  }

  final body = jsonDecode(utf8.decode(res.bodyBytes));
  if (res.statusCode == 401) throw ScoreException('API 키가 올바르지 않습니다.');
  if (res.statusCode == 429) throw ScoreException('사용량 한도에 도달했습니다. 잠시 후 다시 시도하세요.');
  if (res.statusCode != 200) {
    final m = (body is Map && body['error'] is Map) ? body['error']['message'] : null;
    throw ScoreException('채점에 실패했습니다 (${res.statusCode}) ${m ?? ''}');
  }

  final blocks = (body['content'] as List?) ?? [];
  final tool = blocks.firstWhere((b) => b is Map && b['type'] == 'tool_use', orElse: () => null);
  if (tool == null) throw ScoreException('모델 응답이 비어 있습니다. 다시 시도하세요.');

  final by = <int, Map>{};
  for (final e in ((tool['input'] as Map)['units'] as List? ?? [])) {
    if (e is Map && e['unit'] is int && unitNames.containsKey(e['unit'])) by[e['unit'] as int] = e;
  }
  return [for (var n = 1; n <= 18; n++) _unit(n, by[n])]; // 빠진 단위는 '없음 + 낮은 신뢰도'
}

Unit _unit(int n, Map? e) {
  var acc = (e?['accuracy'] as String?) ?? 'absent';
  if (!const ['correct', 'distorted', 'absent'].contains(acc)) acc = 'absent';
  double conf = ((e?['confidence'] as num?) ?? 0.3).toDouble();
  conf = conf < 0 ? 0 : (conf > 1 ? 1 : conf);
  String? pl = e?['placement'] as String?;
  if (acc == 'absent') {
    pl = null;
  } else if (pl != 'proper' && pl != 'poor') {
    pl = 'proper';
    if (conf > 0.5) conf = 0.5;
  }
  final b = (e?['bbox'] as List?)?.map((x) => (x as num).toDouble()).toList();
  return Unit(
    n: n,
    name: unitNames[n]![0],
    acc: acc,
    pl: pl,
    conf: conf,
    bbox: (b != null && b.length == 4 && acc != 'absent') ? b : null,
    reason: (e?['reason'] as String?) ?? (e == null ? '모델 응답에 없음' : ''),
  );
}
