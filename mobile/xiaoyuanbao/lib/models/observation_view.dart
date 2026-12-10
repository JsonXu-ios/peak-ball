import 'dart:convert';

typedef Json = Map<String, dynamic>;

Json object(dynamic value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } catch (_) {
      return {};
    }
  }
  return value is Map ? Map<String, dynamic>.from(value) : {};
}

List<dynamic> array(dynamic value) => value is List ? value : [];
String text(dynamic value, [String fallback = '—']) =>
    value == null || '$value'.trim().isEmpty ? fallback : '$value'.trim();
double? number(dynamic value) {
  if (value is bool || value == null) return null;
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  return parsed != null && parsed.isFinite ? parsed : null;
}

bool whole(dynamic value, [int minimum = 0]) {
  final n = number(value);
  return n != null && n >= minimum && n == n.roundToDouble();
}

String decimal(dynamic value, [int precision = 2]) =>
    number(value)?.toStringAsFixed(precision) ?? '—';
String percent(dynamic value, {bool signed = false}) {
  final n = number(value);
  return n == null
      ? '—'
      : '${signed && n > 0 ? '+' : ''}${n.toStringAsFixed(1)}%';
}

String amount(dynamic value) {
  final n = number(value);
  if (n == null) return '—';
  final sign = n > 0
      ? '+'
      : n < 0
      ? '−'
      : '';
  final absolute = n.abs();
  if (absolute >= 100000000) {
    return '$sign${(absolute / 100000000).toStringAsFixed(2)}亿';
  }
  if (absolute >= 10000) {
    return '$sign${((absolute / 1000).round() / 10).toStringAsFixed(1)}万';
  }
  return '$sign${absolute.toStringAsFixed(0)}元';
}

String day(DateTime date) => date.toIso8601String().substring(0, 10);
String historyResult(Json match, String team) {
  const labels = {'win': '胜', 'draw': '平', 'loss': '负'};
  final saved = labels[match['result']];
  if (saved != null) return saved;
  if (!whole(match['homeScore']) || !whole(match['awayScore'])) return '—';
  final home = number(match['homeScore'])!, away = number(match['awayScore'])!;
  final venue = match['venue'];
  final atHome =
      venue == 'home' ||
      venue != 'away' && team.isNotEmpty && team == match['home'];
  final atAway =
      venue == 'away' ||
      venue != 'home' && team.isNotEmpty && team == match['guest'];
  if (atHome == atAway) return '—';
  if (home == away) return '平';
  return (home > away) == atHome ? '胜' : '负';
}

DateTime beijingNow() => DateTime.now().toUtc().add(const Duration(hours: 8));
String kickoff(dynamic raw) {
  final date = DateTime.tryParse(text(raw, ''));
  return date == null
      ? '—'
      : date
            .toUtc()
            .add(const Duration(hours: 8))
            .toIso8601String()
            .substring(11, 16);
}

typedef SportteryCardValues = ({
  List<double?> odds,
  List<double?> simulatedShares,
});

SportteryCardValues sportteryCardValues(Json row) {
  final saved = row['sportteryCard'];
  List<double?> triple(dynamic raw) {
    final values = array(raw);
    return List.generate(
      3,
      (i) => i < values.length ? number(values[i]) : null,
    );
  }

  if (saved is Map) {
    return (
      odds: triple(saved['odds']),
      simulatedShares: triple(saved['simulatedShares']),
    );
  }
  final analysis = object(row['frontendAnalysis']);
  final markets = array(
    object(analysis['roiSimulation'])['markets'],
  ).map(object);
  final official = markets
      .where((m) => m['key'] == 'sporttery' && m['simulated'] != true)
      .firstOrNull;
  final simulated = markets
      .where(
        (m) =>
            m['simulated'] == true &&
            (m['key'] == 'sportterySim' || m['key'] == 'sporttery'),
      )
      .firstOrNull;
  final company = array(
    row['companyQuotes'],
  ).map(object).where((q) => q['key'] == 'sporttery').firstOrNull;
  final latest = triple(object(company?['euroOdds'])['latest']);
  List<double?> outcomes(Json? market, String field, String summaryField) {
    final summary = object(market?[summaryField]);
    final items = array(market?['bookmakerByOutcome']).map(object);
    return [
      for (final direction in ['home', 'draw', 'away'])
        number(
          items
                  .where((item) => item['outcome'] == direction)
                  .firstOrNull?[field] ??
              summary[direction],
        ),
    ];
  }

  final prices = outcomes(official, 'odds', 'odds');
  final shares = outcomes(simulated, 'retailShare', 'retailDistribution');
  final hasShares = shares.any((s) => s != null && s > 0 && s <= 100);
  return (
    odds: [
      for (var i = 0; i < 3; i++)
        if (official?['oddsAvailable'] == true && (prices[i] ?? 0) > 1)
          prices[i]
        else if ((latest[i] ?? 0) > 1)
          latest[i]
        else
          null,
    ],
    simulatedShares: [
      for (final share in shares)
        if (share != null && share >= 0 && share <= 100 && hasShares)
          share
        else
          null,
    ],
  );
}

/// 入选平收缩开关（设置页切换，默认关闭 = 原样入选）。
bool tightenDrawSelection = false;

/// 收缩门槛：只保留模型平局分 ≥ 此值的入选平。取自 11/01–11/22 入选场次
/// （模型 sporttery-draw-observation-v2-20261123）的分数前 30%；模型重训后需要重新确定。
const tightenMinScore = 0.2832;

class ObservationView {
  ObservationView(this.row);
  final Json row;
  String get id => text(row['matchId'], '');
  bool get sporttery => text(row['jingcaiId'], '').isNotEmpty;

  /// 竞彩单关（来自源站列表的说明文字）。
  bool get singleSpf => row['singleSpf'] == true;
  bool get singleRqspf => row['singleRqspf'] == true;
  String get singleLabel => singleSpf && singleRqspf
      ? '胜平负+让球单关'
      : singleSpf
      ? '胜平负单关'
      : singleRqspf
      ? '让球单关'
      : '';
  Json get analysis => object(row['frontendAnalysis']);
  Json get signal =>
      object(row[sporttery ? 'frozenDrawSignal' : 'nonSportterySignal']);
  bool get validSelectionMetadata =>
      !sporttery ||
      signal['selectionVersion'] == 'jc-h2h-required-v1' &&
          signal['minimumHeadToHead'] == 1 &&
          whole(signal['headToHeadSample']) &&
          (signal['state'] != 'selected' ||
              number(signal['headToHeadSample'])! >= 1);
  bool get selected =>
      signal['state'] == 'selected' &&
      validSelectionMetadata &&
      !trimmedByTightening;

  /// 原本入选，但开启「入选平收缩」后因模型分不足被去掉。
  bool get trimmedByTightening =>
      tightenDrawSelection &&
      signal['state'] == 'selected' &&
      (number(signal['score']) ?? -1) < tightenMinScore;
  bool get confirmed =>
      row['settled'] == true &&
      row['regulationSettled'] == true &&
      whole(row['homeScore']) &&
      whole(row['awayScore']);
  bool get draw =>
      confirmed && number(row['homeScore']) == number(row['awayScore']);
  String get primaryLabel {
    if (!validSelectionMetadata) return '待更新';
    if (selected) {
      return !confirmed
          ? '入选平 · 待赛果'
          : draw
          ? '命中平局'
          : '入选 · 未打平';
    }
    if (trimmedByTightening) return '收缩未入选';
    if (signal['state'] == 'not_selected') return '未入选';
    return '数据不足';
  }

  List<double?> get average {
    final local = object(analysis['localMarket']);
    final odds = object(local['odds']);
    final source = analysis.containsKey('averageEuroOdds')
        ? array(analysis['averageEuroOdds'])
        : local['key'] == 'localAverageOdds' && local['oddsAvailable'] == true
        ? [odds['home'], odds['draw'], odds['away']]
        : [];
    return List.generate(
      3,
      (i) =>
          i < source.length && source[i] is num && (number(source[i]) ?? 0) > 0
          ? number(source[i])
          : null,
    );
  }

  String? get alternative {
    if (!selected) return null;
    final a = average;
    if (a[0] == null ||
        a[2] == null ||
        a[0]! <= 1 ||
        a[2]! <= 1 ||
        (a[0]! - a[2]!).abs() <= 1e-9) {
      return null;
    }
    return a[0]! < a[2]! ? 'home' : 'away';
  }

  String get alternativeLabel => alternative == null
      ? '暂无'
      : alternative == 'home'
      ? '主胜'
      : '客胜';
  bool get alternativeHit =>
      alternative != null &&
      confirmed &&
      !draw &&
      (number(row['homeScore'])! > number(row['awayScore'])!
              ? 'home'
              : 'away') ==
          alternative;
  String get alternativeOutcome => alternative == null
      ? (selected ? '均赔不足或同价' : '未入选')
      : !confirmed
      ? '待赛果核对'
      : draw
      ? '主选平命中'
      : alternativeHit
      ? '次选命中'
      : '主次均未命中';
  List<double?> get probabilities {
    final result = ['winProbability', 'drawProbability', 'loseProbability'].map(
      (key) {
        final raw = analysis[key];
        final n = raw is num ? number(raw) : null;
        return n != null && n >= 0 && n <= 100 ? n : null;
      },
    ).toList();
    return result.any((n) => n != null && n > 0) ? result : [null, null, null];
  }

  List<double?> get differences {
    final quotes = array(row['companyQuotes']).map(object).toList();
    List<dynamic> prices(String key) => array(
      object(
        quotes.where((q) => q['key'] == key).firstOrNull?['euroOdds'],
      )['latest'],
    );
    final w = prices('william'), s = prices('sporttery');
    return List.generate(3, (i) {
      final a = i < w.length ? number(w[i]) : null,
          b = i < s.length ? number(s[i]) : null;
      return a == null || b == null || a <= 0 || b <= 0
          ? null
          : ((a - b) * 100).round() / 100;
    });
  }

  String get totalsLabel {
    if (!sporttery) return '非竞彩';
    final t = object(row['totalsPrediction']);
    if (!_validTotals(t)) return '暂无';
    return '${t['direction'] == 'over' ? '大' : '小'} ${number(t['line'])!.toString().replaceFirst(RegExp(r'\.0$'), '')}';
  }

  bool _validTotals(Json t) {
    final line = number(t['line']);
    final direction = t['direction'];
    return sporttery &&
        t['state'] == 'recommended' &&
        text(t['modelVersion'], '').isNotEmpty &&
        ['over', 'under'].contains(direction) &&
        line != null &&
        line > 0 &&
        (line * 4 - (line * 4).round()).abs() < 1e-9 &&
        (number(t[direction == 'over' ? 'overWater' : 'underWater']) ?? 0) > 0;
  }

  String get totalsOutcome {
    final t = object(row['totalsPrediction']);
    if (!_validTotals(t)) return '';
    if (!confirmed) return '待赛果核对';
    final q = (number(t['line'])! * 4).round();
    final parts = q.isEven ? [q / 4] : [(q - 1) / 4, (q + 1) / 4];
    final goals = number(row['homeScore'])! + number(row['awayScore'])!;
    int wins = 0, losses = 0;
    for (final part in parts) {
      final delta = t['direction'] == 'over' ? goals - part : part - goals;
      if (delta > 0) wins++;
      if (delta < 0) losses++;
    }
    return wins == parts.length
        ? '全赢'
        : losses == parts.length
        ? '全输'
        : wins > 0
        ? '赢半'
        : losses > 0
        ? '输半'
        : '走盘';
  }

  Json cupStanding(bool home) {
    final h = object(row['history']);
    final summary = object(h['leagueSummary'] ?? h['league_summary']);
    final legacy = object(h['leagueStat'] ?? h['league_stat']);
    final name = text(row[home ? 'home' : 'guest'], '').trim();
    if (name.isEmpty) return {};
    final entries = array(
      summary['cupRank'] ?? h['cupRank'] ?? legacy['cupRank'],
    ).map(object).where((r) => text(r['teamName'], '').trim() == name);
    return entries.length == 1 ? entries.single : {};
  }

  Json standing(bool home) {
    final cup = cupStanding(home);
    if (cup.isNotEmpty) return cup;
    final history = object(row['history']);
    final summary = object(
      history['leagueSummary'] ?? history['league_summary'],
    );
    return object(object(summary[home ? 'home' : 'guest'])['all']);
  }

  int? standingPoints(bool home) {
    int? points(dynamic value) {
      final n = number(value);
      return n != null && n == n.truncateToDouble() ? n.toInt() : null;
    }

    final total = standing(home);
    for (final key in ['point', 'totalScore', 'points', 'integral', 'score']) {
      final value = points(total[key]);
      if (value != null) return value;
    }
    final history = object(row['history']);
    if (cupStanding(home).isNotEmpty) return null;
    final rankings = object(history['rankData'] ?? history['rank_data']);
    final name = text(row[home ? 'home' : 'guest'], '');
    if (name.isEmpty) return null;
    // Match and standings feeds use different team ID systems.
    final matching = array(
      rankings['total'],
    ).map(object).where((entry) => text(entry['name'], '') == name);
    if (matching.length != 1) return null;
    final entry = matching.single;
    for (final field in ['rank', 'game']) {
      if (number(total[field]) != null &&
          number(entry[field]) != number(total[field])) {
        return null;
      }
    }
    return points(entry['totalScore']);
  }

  String standingText(bool home) {
    final s = standing(home);
    return '排名 ${whole(s['rank'], 1) ? s['rank'] : '—'}  已赛 ${whole(s['game']) ? s['game'] : '—'}';
  }

  String ratio(String key) {
    final history = object(row[key]);
    return (number(history['sample']) ?? 0) > 0
        ? '${history['draws']}/${history['sample']}'
        : '—';
  }

  String get secondaryLabel {
    if (!sporttery) return '非竞彩独立观察';
    final secondary = object(row['secondaryDecision']);
    // Offline list rows store the decision and its rule metadata. The optional
    // explanation is available in the full payload only.
    if (secondary['version'] != 'secondary-v4-h2h-required' ||
        secondary['threshold'] != .225 ||
        secondary['minimumHeadToHead'] != 1 ||
        !whole(secondary['headToHeadSample']) ||
        !validSelectionMetadata) {
      return '二次筛选待更新';
    }
    if (secondary['decision'] == 'retained') {
      return selected && number(secondary['headToHeadSample'])! >= 1
          ? '二次保留'
          : '二次筛选待更新';
    }
    return secondary['decision'] == 'rejected'
        ? '二次剔除'
        : secondary['decision'] == 'not_selected'
        ? '未二次入选'
        : '二次数据不足';
  }

  bool get secondaryEnhanced {
    if (secondaryLabel != '二次保留') return false;
    if (row['secondaryEnhanced'] is bool) {
      return row['secondaryEnhanced'] == true;
    }
    final official = array(
      object(analysis['weightedFeatureInputs'])['officialProfitRates'],
    );
    if (official.length != 3 ||
        !official.every((v) => v is num && v.isFinite)) {
      return false;
    }
    final markets = array(object(analysis['roiSimulation'])['markets'])
        .map(object)
        .where(
          (m) =>
              m['simulated'] == true &&
              m['key'] != 'sportteryRqspf' &&
              m['key'] != 'sportteryRqspfSim',
        );
    final market = markets.singleOrNull;
    if (market == null || market['oddsAvailable'] != true) return false;
    final outcomes = array(market['bookmakerByOutcome']).map(object);
    final simulated = <double>[];
    for (final direction in ['home', 'draw', 'away']) {
      final outcome = outcomes
          .where((o) => o['outcome'] == direction)
          .singleOrNull;
      if (outcome == null || outcome['available'] != true) return false;
      final odds = outcome['odds'],
          stake = outcome['totalStake'],
          profit = outcome['bookmakerProfit'];
      if (odds is! num ||
          !odds.isFinite ||
          odds <= 0 ||
          stake is! num ||
          !stake.isFinite ||
          stake <= 0 ||
          profit is! num ||
          !profit.isFinite) {
        return false;
      }
      final rate = profit * 100 / stake;
      if (!rate.isFinite) return false;
      simulated.add(rate);
    }
    final officialRates = official.cast<num>();
    final lowestOfficial = officialRates.reduce((a, b) => a < b ? a : b);
    final lowestSimulated = simulated.reduce((a, b) => a < b ? a : b);
    for (var i = 0; i < 3; i++) {
      if (officialRates[i] <= lowestOfficial + 1e-9 &&
          simulated[i] <= lowestSimulated + 1e-9) {
        return false;
      }
    }
    return true;
  }

  String get scoreLabel {
    if (secondaryLabel != '二次保留') return '未二次入选';
    final score = object(row['scoreRecommendation']);
    final scores = array(score['scores']).map(object).toList();
    if (score['version'] != 'draw-score-dynamic-v2' ||
        score['state'] != 'recommended' ||
        scores.length != 2 ||
        scores.any(
          (s) =>
              !whole(s['home']) ||
              number(s['home'])! > 6 ||
              s['home'] != s['away'],
        ) ||
        scores[0]['home'] == scores[1]['home'] ||
        text(score['reason'], '').isEmpty) {
      return '暂无推荐';
    }
    return '首选 ${scores[0]['home']}:${scores[0]['away']} · 备选 ${scores[1]['home']}:${scores[1]['away']}';
  }
}
