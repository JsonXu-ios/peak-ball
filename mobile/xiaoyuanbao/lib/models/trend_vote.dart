// 三条趋势路线（战绩 / 指数 / 盈亏）各得出胜平负，再投票得最终结论。
// 规则按用户口述逐条实现，阈值集中在下面常量里，便于以后调整。
import 'observation_view.dart';
import 'profit_book.dart';

/// 0 主胜，1 平局，2 客胜。
const outcomeLabels = ['主胜', '平局', '客胜'];

const recentCount = 3; // 主客队最近战绩场数
const headToHeadCount = 3; // 历史交锋场数
const euroDrawFloor = 2.1; // 平均欧赔主客都 ≥ 此值判平
const asianDrawLine = 0.25; // 亚盘盘口绝对值 ≤ 此值判平
const simLossCut = 6.0; // 模拟亏损 > 6% 的方向去掉
const realLossCut = 26.0; // 竞彩/欧赔真实亏损 > 26% 的方向去掉
const simSmall = 6.0; // 模拟「小赚或小亏」：盈亏率在 ±6% 内
const heatDrawGap = 6.0; // 亚盘两边赔率相差 ≤ 6% 判平

class TrendVote {
  const TrendVote(this.source, this.outcome, this.detail);
  final String source;

  /// null = 本项缺数据，不投票。
  final int? outcome;
  final String detail;
}

class TrendRoute {
  const TrendRoute(this.name, this.votes, this.result, this.note);
  final String name;
  final List<TrendVote> votes;

  /// null = 本路线无结论（缺数据或被剔除）。
  final int? result;
  final String note;
}

class TrendDecision {
  const TrendDecision(this.routes, this.outcomes, this.note);
  final List<TrendRoute> routes;

  /// 最终结论：1 个或 2 个方向；为空表示放弃/剔除/无结论。
  final List<int> outcomes;
  final String note;
  String get label => outcomes.isEmpty
      ? note
      : outcomes.map((o) => outcomeLabels[o]).join(' / ');
}

int? _outcomeFromText(dynamic raw) {
  final values = array(raw);
  if (values.length != 1) return null;
  return switch (text(values.first, '')) {
    '胜' => 0,
    '平' => 1,
    '负' => 2,
    _ => null,
  };
}

String _odds3(List<double?> o) =>
    o.map((v) => v == null ? '—' : v.toStringAsFixed(2)).join(' / ');

/// 投票：票数最多者胜；两个方向同票时去掉这两个，选剩下的（剩下的必须有票），
/// 否则剔除。三方向同票也剔除。
({int? result, String note}) tally(List<TrendVote> votes) {
  final counts = [0, 0, 0];
  for (final v in votes) {
    if (v.outcome != null) counts[v.outcome!]++;
  }
  final total = counts.fold(0, (a, b) => a + b);
  final tally = '票数 主${counts[0]} 平${counts[1]} 客${counts[2]}';
  if (total == 0) return (result: null, note: '没有可投票的数据');
  final top = counts.reduce((a, b) => a > b ? a : b);
  final leaders = [
    for (var i = 0; i < 3; i++)
      if (counts[i] == top) i,
  ];
  if (leaders.length == 1) return (result: leaders.first, note: tally);
  if (leaders.length == 2) {
    final rest = 3 - leaders[0] - leaders[1];
    if (counts[rest] > 0) {
      return (result: rest, note: '$tally，两方同票，取落下的${outcomeLabels[rest]}');
    }
    return (result: null, note: '$tally，两方同票且第三方无票，剔除');
  }
  return (result: null, note: '$tally，三方同票，剔除');
}

// ---------------- 路线一：战绩 ----------------

int _points(String result) => switch (result) {
  'win' => 3,
  'draw' => 1,
  _ => 0,
};

TrendRoute recordRoute(Json row) {
  List<Json> recent(String key, int n) =>
      array(object(row[key])['matches']).map(object).take(n).toList();
  final home = recent('homeRecent', recentCount);
  final away = recent('awayRecent', recentCount);
  final h2h = recent('headToHead', headToHeadCount);
  String form(List<Json> ms) => ms
      .map(
        (m) => switch (text(m['result'], '')) {
          'win' => '胜',
          'draw' => '平',
          'loss' => '负',
          _ => '?',
        },
      )
      .join('');
  final homeForm = home.fold(0, (s, m) => s + _points(text(m['result'], '')));
  final awayForm = away.fold(0, (s, m) => s + _points(text(m['result'], '')));
  var homeH2h = 0, awayH2h = 0;
  for (final m in h2h) {
    // 交锋 result 以本场主队为视角。
    switch (text(m['result'], '')) {
      case 'win':
        homeH2h += 3;
      case 'draw':
        homeH2h += 1;
        awayH2h += 1;
      case 'loss':
        awayH2h += 3;
    }
  }
  final votes = [
    TrendVote('主队近$recentCount场', null, '${form(home)} = $homeForm 分'),
    TrendVote('客队近$recentCount场', null, '${form(away)} = $awayForm 分'),
    TrendVote(
      '交锋近${h2h.length}场',
      null,
      h2h.isEmpty ? '无交锋' : '${form(h2h)}（主队视角）主 $homeH2h · 客 $awayH2h',
    ),
  ];
  if (home.isEmpty || away.isEmpty) {
    return TrendRoute('战绩', votes, null, '主队或客队缺少近期战绩');
  }
  final h = homeForm + homeH2h, a = awayForm + awayH2h;
  final result = h > a
      ? 0
      : h == a
      ? 1
      : 2;
  return TrendRoute('战绩', votes, result, '合计 主 $h 分 · 客 $a 分');
}

// ---------------- 路线二：指数 ----------------

/// 单家欧赔：平局赔率下降 → 平（最优先）；主升客降 → 客；主降客升 → 主；
/// 否则即时赔率最低的方向。
TrendVote movementVote(
  String source,
  List<double?> opening,
  List<double?> latest,
) {
  if (latest.any((v) => v == null)) {
    return TrendVote(source, null, '缺即时赔率');
  }
  final l = latest.cast<double>();
  final hasOpening = opening.every((v) => v != null);
  final desc = hasOpening
      ? '初 ${_odds3(opening)} → 即 ${_odds3(latest)}'
      : '即 ${_odds3(latest)}';
  if (hasOpening) {
    final o = opening.cast<double>();
    if (l[1] < o[1]) return TrendVote(source, 1, '$desc，平局降');
    if (l[0] > o[0] && l[2] < o[2]) return TrendVote(source, 2, '$desc，主升客降');
    if (l[0] < o[0] && l[2] > o[2]) return TrendVote(source, 0, '$desc，主降客升');
  }
  final low = l.reduce((a, b) => a < b ? a : b);
  final lows = [
    for (var i = 0; i < 3; i++)
      if (l[i] == low) i,
  ];
  if (lows.length != 1) return TrendVote(source, null, '$desc，最低赔率并列');
  return TrendVote(source, lows.first, '$desc，${outcomeLabels[lows.first]}最低');
}

TrendRoute indexRoute(Json row) {
  final analysis = object(row['frontendAnalysis']);
  final votes = <TrendVote>[];

  final avg = ObservationView(row).average;
  if (avg[0] == null || avg[2] == null) {
    votes.add(const TrendVote('平均欧赔', null, '缺平均欧赔'));
  } else if (avg[0]! >= euroDrawFloor && avg[2]! >= euroDrawFloor) {
    votes.add(TrendVote('平均欧赔', 1, '${_odds3(avg)}，主客都 ≥ $euroDrawFloor'));
  } else {
    final o = avg[0]! < avg[2]!
        ? 0
        : avg[0]! > avg[2]!
        ? 2
        : 1;
    votes.add(TrendVote('平均欧赔', o, '${_odds3(avg)}，${outcomeLabels[o]}低'));
  }

  final asian = object(row['asianHandicap']);
  final line = number(analysis['yapanpankou2']);
  final water = array(asian['latestOdds']).map(number).toList();
  if (text(asian['latest'], '').isEmpty ||
      line == null ||
      water.length < 2 ||
      water[0] == null ||
      water[1] == null) {
    votes.add(const TrendVote('亚盘', null, '缺即时亚盘'));
  } else {
    final desc =
        '${text(asian['latest'])} 水位 ${water[0]!.toStringAsFixed(2)} / ${water[1]!.toStringAsFixed(2)}';
    if (line.abs() <= asianDrawLine + 1e-9) {
      votes.add(TrendVote('亚盘', 1, '$desc，盘口在 ±$asianDrawLine 内'));
    } else if (water[0] == water[1]) {
      votes.add(TrendVote('亚盘', null, '$desc，水位相同'));
    } else {
      final o = water[0]! < water[1]! ? 0 : 2;
      votes.add(TrendVote('亚盘', o, '$desc，${o == 0 ? '主' : '客'}水低'));
    }
  }

  votes.add(
    movementVote(
      '竞彩',
      companyEuroOdds(row, 'sporttery', 'opening'),
      companyEuroOdds(row, 'sporttery'),
    ),
  );

  final william = companyEuroOdds(row, 'william');
  final useWilliam = william.every((v) => v != null);
  final bet365 = companyEuroOdds(row, 'bet365');
  final company = useWilliam ? 'william' : 'bet365';
  final companyLatest = useWilliam ? william : bet365;
  final excluded = companyLatest.any((v) => v == null);
  votes.add(
    excluded
        ? const TrendVote('威廉', null, '威廉和 Bet365 都没有即时欧赔')
        : movementVote(
            useWilliam ? '威廉' : 'Bet365（威廉缺）',
            companyEuroOdds(row, company, 'opening'),
            companyLatest,
          ),
  );

  final latestStage = array(
    analysis['comparisonStages'],
  ).map(object).where((s) => s['key'] == 'latest').firstOrNull;
  for (final (source, raw) in [
    ('凯利', analysis['kailiresult']),
    ('威廉−体彩', analysis['ticairesult']),
    ('威廉−均赔', object(latestStage?['williamAverage'])['result']),
  ]) {
    final o = _outcomeFromText(raw);
    votes.add(
      TrendVote(source, o, o == null ? '无即时结论' : '即时 ${outcomeLabels[o]}'),
    );
  }

  if (excluded) {
    return TrendRoute('指数', votes, null, '威廉和 Bet365 都没有数据，本场剔除');
  }
  final t = tally(votes);
  return TrendRoute('指数', votes, t.result, t.note);
}

// ---------------- 路线三：盈亏 ----------------

String _rates(List<double?> r) => r
    .map((v) => v == null ? '—' : '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)}%')
    .join(' / ');

/// 竞彩 / 欧赔：去掉模拟亏损 > 6% 和真实亏损 > 26% 的方向；
/// 真实盈利最大的方向若没被去掉、且模拟只是小赚或小亏（±6%），选它；
/// 否则在剩下方向里选模拟盈利最大的。
TrendVote bookVote(String source, ProfitBook real, ProfitBook sim) {
  final r = real.rates, s = sim.rates;
  if (s.any((v) => v == null)) return TrendVote(source, null, '缺模拟盈亏');
  final realOk = r.every((v) => v != null);
  final removed = {
    for (var i = 0; i < 3; i++)
      if (s[i]! < -simLossCut || (realOk && r[i]! < -realLossCut)) i,
  };
  final desc =
      '${realOk ? '真实 ${_rates(r)}；' : ''}模拟 ${_rates(s)}'
      '${removed.isEmpty ? '' : '；去掉${removed.map((i) => outcomeLabels[i]).join('、')}'}';
  if (realOk) {
    var big = 0;
    for (var i = 1; i < 3; i++) {
      if (r[i]! > r[big]!) big = i;
    }
    if (!removed.contains(big) && r[big]! > 0 && s[big]!.abs() <= simSmall) {
      return TrendVote(
        source,
        big,
        '$desc；真实赚大头且模拟小赚/小亏，选${outcomeLabels[big]}',
      );
    }
  }
  final left = [
    for (var i = 0; i < 3; i++)
      if (!removed.contains(i)) i,
  ];
  if (left.isEmpty) return TrendVote(source, null, '$desc；没有剩下的方向');
  var best = left.first;
  for (final i in left) {
    if (s[i]! > s[best]!) best = i;
  }
  return TrendVote(source, best, '$desc；模拟最赚 ${outcomeLabels[best]}');
}

TrendRoute profitRoute(Json row) {
  final analysis = object(row['frontendAnalysis']);
  final card = sportteryCardValues(row);
  final official = roiMarket(
    row,
    (m) => m['key'] == 'sporttery' && m['simulated'] != true,
  );
  final euroPrices = [for (final q in euroSettlementQuotes(row)) q.value];
  final votes = <TrendVote>[
    bookVote(
      '竞彩',
      ProfitBook(
        marketBook(official, perOutcome: true).shares,
        card.odds,
        perOutcome: true,
      ),
      ProfitBook(card.simulatedShares, card.odds, perOutcome: true),
    ),
    bookVote(
      '威廉欧赔',
      ProfitBook(
        ObservationView(row).probabilities,
        euroPrices,
        perOutcome: true,
      ),
      ProfitBook(card.simulatedShares, euroPrices, perOutcome: true),
    ),
  ];

  // 竞彩让球：只看真实支持率（不考虑模拟），去掉亏损 > 26%，选最赚；让胜=胜 让平=平 让负=负。
  final handicap = marketBook(
    roiMarket(
      row,
      (m) => m['key'] == 'sportteryRqspf' && m['simulated'] != true,
    ),
  );
  final hr = handicap.rates;
  if (hr.any((v) => v == null)) {
    votes.add(const TrendVote('竞彩让球', null, '缺让球支持率或指数'));
  } else {
    final left = [
      for (var i = 0; i < 3; i++)
        if (hr[i]! >= -realLossCut) i,
    ];
    if (left.isEmpty) {
      votes.add(
        TrendVote('竞彩让球', null, '${_rates(hr)}；三个方向都亏损 > $realLossCut%'),
      );
    } else {
      var best = left.first;
      for (final i in left) {
        if (hr[i]! > hr[best]!) best = i;
      }
      const names = ['让胜', '让平', '让负'];
      votes.add(TrendVote('竞彩让球', best, '${_rates(hr)}；${names[best]}最赚'));
    }
  }

  // 亚盘热度：两边赔率（1 + 水位）低的一方；相差 6% 以内判平。
  final heat = waterBook(analysis['yapantouzhu'], object(row['asianHandicap']));
  final o = heat.odds;
  if (o.any((v) => v == null)) {
    votes.add(const TrendVote('亚盘热度', null, '缺亚盘水位'));
  } else {
    final gap = (o[0]! - o[1]!).abs() / (o[0]! < o[1]! ? o[0]! : o[1]!) * 100;
    final desc =
        '赔率 ${o[0]!.toStringAsFixed(2)} / ${o[1]!.toStringAsFixed(2)}，相差 ${gap.toStringAsFixed(1)}%';
    final outcome = gap <= heatDrawGap
        ? 1
        : o[0]! < o[1]!
        ? 0
        : 2;
    votes.add(TrendVote('亚盘热度', outcome, desc));
  }

  final t = tally(votes);
  return TrendRoute('盈亏', votes, t.result, t.note);
}

// ---------------- 最终 ----------------

/// 卡片用的精简结果（同步时写入离线缓存，免得每张卡片都读完整明细）。
Json trendSummary(Json row) {
  final d = decideTrends(row);
  return {'outcomes': d.outcomes, 'note': d.note, 'rule': trendRule};
}

/// 最终投票规则的版本；离线缓存里的旧结果按它重算。
const trendRule = 'single-v2';

/// 最终投票只出一个方向：
/// 两条以上路线相同 → 取它；只有一条路线有结论 → 取它；
/// 两条路线各不相同（第三条无结论）→ 取平均欧赔低的那个；三条各不相同 → 放弃。
TrendDecision decideTrends(Json row) {
  final routes = [recordRoute(row), indexRoute(row), profitRoute(row)];
  if (routes[1].result == null && routes[1].note.contains('Bet365 都没有')) {
    return TrendDecision(routes, const [], '剔除（威廉和 Bet365 都没有数据）');
  }
  final counts = [0, 0, 0];
  for (final r in routes) {
    if (r.result != null) counts[r.result!]++;
  }
  final voted = [
    for (var i = 0; i < 3; i++)
      if (counts[i] > 0) i,
  ];
  if (voted.isEmpty) return TrendDecision(routes, const [], '无结论');
  if (voted.length == 3) {
    return TrendDecision(routes, const [], '三条路线各不相同，放弃');
  }
  if (voted.length == 1) {
    return TrendDecision(
      routes,
      voted,
      counts[voted.single] == 1 ? '只有一条路线有结论' : '路线一致',
    );
  }
  final lead = counts[voted[0]] > counts[voted[1]] ? voted[0] : voted[1];
  if (counts[voted[0]] != counts[voted[1]]) {
    return TrendDecision(routes, [lead], '两条路线相同');
  }
  final average = ObservationView(row).average;
  final x = average[voted[0]], y = average[voted[1]];
  if (x == null || y == null || x == y) {
    return TrendDecision(routes, const [], '两条路线不同且均赔分不出高低，放弃');
  }
  return TrendDecision(routes, [x < y ? voted[0] : voted[1]], '两条路线不同，取均赔低的');
}

// ---------------- 你大概会选 ----------------
// 按用户口述的选法整理（七场比赛 2026-11-27 至 12-01，加 12-02 讲的先后顺序），依次判断：
// 1. 竞彩主客赔率都 ≥ myEvenOdds：势均力敌，选平（即使平局被二次剔除）。
// 2. 次选的竞彩赔率 < myStrongOdds：相信强队，跟次选。
// 3. 其余按用户的优先级逐条往下看：盈亏 → 威廉−体彩 → 模拟支持率 → 模拟−竞彩 →
//    竞彩赔率 → 亚盘热度。每条给出「反对次选 / 支持次选 / 看不清」，第一条看得清的
//    就定：支持则跟次选；反对则改选——没被二次剔除改平局，被剔除改另一边。
// 未入选平的比赛一般不买。这是在预测「用户会怎么选」，不是在预测赛果；
// 各个分界只贴合了七场比赛，「看不清」的范围是开发时定的，样本很少。

const myLowOdds = 2.0; // 竞彩赔率低于此值，用户不喜欢
const myHeavyShare = 50.0; // 模拟支持率达到此值算「压力很大」
const myLightShare = 40.0; // 模拟支持率低于此值算「压力不大」；两者之间看不清
const myShareGap = 10.0; // 模拟支持率比竞彩真实支持率高出这么多算反对
const myShareClose = 5.0; // 高出不超过这么多算支持；两者之间看不清
const myDiffClear = 0.05; // 威廉−体彩的绝对值不到此值算看不清
const myStrongOdds = 1.8; // 次选的竞彩赔率低于此值：用户相信强队
const myEvenOdds = 2.2; // 竞彩主客赔率都不低于此值：势均力敌

class MyDoubt {
  const MyDoubt(this.name, this.lean, this.detail);
  final String name;

  /// -1 = 反对次选；1 = 支持次选；0 = 看不清；null = 缺数据。
  final int? lean;
  final String detail;
  bool get hit => lean == -1;
}

class MyRead {
  const MyRead(this.pick, this.alternative, this.doubts, this.note, [this.at]);

  /// 预测用户会选的方向；null = 一般不买或缺数据。
  final int? pick;
  final int? alternative;
  final List<MyDoubt> doubts;
  final String note;

  /// 由第几条（从 0 起）定下来的；null = 不是按优先级定的。
  final int? at;
  int get count => doubts.where((d) => d.hit).length;
}

MyRead myRead(Json row) {
  final view = ObservationView(row);
  if (!view.selected) {
    return const MyRead(null, null, [], '没有入选平，你一般不买这场');
  }
  final side = view.alternative;
  if (side == null) {
    return const MyRead(null, null, [], '主客均赔缺失或相同，没有次选');
  }
  final a = side == 'home' ? 0 : 2;
  final name = outcomeLabels[a];
  final card = sportteryCardValues(row);
  String pct(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';

  final diff = view.differences[a];
  final price = card.odds[a];
  final share = card.simulatedShares[a];

  // 盈亏：按用户的看法以模拟行为准，没有模拟时用真实支持率。
  double? rate(List<double?> realShares, List<double?> odds) =>
      ProfitBook(card.simulatedShares, odds, perOutcome: true).rates[a] ??
      ProfitBook(realShares, odds, perOutcome: true).rates[a];
  final official = roiMarket(
    row,
    (m) => m['key'] == 'sporttery' && m['simulated'] != true,
  );
  final realShares = marketBook(official, perOutcome: true).shares;
  final realShare = realShares.length > a ? realShares[a] : null;
  final shareGap = share == null || realShare == null
      ? null
      : share - realShare;
  final jc = rate(realShares, card.odds);
  final euro = rate(view.probabilities, [
    for (final q in euroSettlementQuotes(row)) q.value,
  ]);

  final water = waterBook(
    object(row['frontendAnalysis'])['yapantouzhu'],
    object(row['asianHandicap']),
  ).odds;
  final mine = water[a == 0 ? 0 : 1], other = water[a == 0 ? 1 : 0];
  final gap = mine == null || other == null
      ? null
      : (mine - other).abs() / (mine < other ? mine : other) * 100;

  int? lean(bool? against, bool? support) => against == null || support == null
      ? null
      : against
      ? -1
      : support
      ? 1
      : 0;
  final bothLose = jc == null || euro == null ? null : jc < 0 && euro < 0;
  final bothWin = jc == null || euro == null ? null : jc > 0 && euro > 0;
  final hotter = gap == null ? null : mine! < other! && gap > heatDrawGap;

  // 顺序就是用户看的顺序：前一条看得清就定了，看不清才往下看。
  final doubts = [
    MyDoubt(
      '盈亏',
      lean(bothLose, bothWin),
      jc == null || euro == null
          ? '缺竞彩或欧赔盈亏'
          : '$name 打出：竞彩 ${pct(jc)}，欧赔 ${pct(euro)}'
                '${bothLose!
                    ? '，两家都亏'
                    : bothWin!
                    ? '，两家都赚'
                    : '，一赚一亏'}',
    ),
    MyDoubt(
      '威廉−体彩',
      lean(
        diff == null ? null : diff >= myDiffClear,
        diff == null ? null : diff <= -myDiffClear,
      ),
      diff == null
          ? '缺威廉或竞彩赔率'
          : '$name 差值 ${diff > 0 ? '+' : ''}${diff.toStringAsFixed(2)}'
                '${diff >= myDiffClear
                    ? '，正数，体彩不怕打出'
                    : diff <= -myDiffClear
                    ? '，负数，体彩看好'
                    : '，几乎没差'}',
    ),
    MyDoubt(
      '模拟支持率',
      lean(
        share == null ? null : share >= myHeavyShare,
        share == null ? null : share < myLightShare,
      ),
      share == null
          ? '缺模拟支持率'
          : '$name ${share.toStringAsFixed(0)}%'
                '${share >= myHeavyShare
                    ? '，压力很大'
                    : share < myLightShare
                    ? '，压力不大'
                    : ''}',
    ),
    MyDoubt(
      '模拟−竞彩',
      lean(
        shareGap == null ? null : shareGap >= myShareGap,
        shareGap == null ? null : shareGap <= myShareClose,
      ),
      shareGap == null
          ? '缺模拟或竞彩支持率'
          : '$name 模拟 ${share!.toStringAsFixed(0)}%，竞彩实际 '
                '${realShare!.toStringAsFixed(0)}%'
                '${shareGap >= myShareGap
                    ? '，模拟高出很多'
                    : shareGap <= myShareClose
                    ? '，差不多'
                    : ''}',
    ),
    MyDoubt(
      '竞彩赔率',
      lean(
        price == null ? null : price < myLowOdds,
        price == null ? null : price >= myLowOdds,
      ),
      price == null
          ? '缺竞彩赔率'
          : '$name ${price.toStringAsFixed(2)}'
                '${price < myLowOdds ? '，低于 2 倍' : ''}',
    ),
    MyDoubt(
      '亚盘热度',
      lean(hotter, hotter == null ? null : !hotter),
      gap == null
          ? '缺亚盘水位'
          : hotter!
          ? '$name 这边更热'
          : '$name 这边不算更热',
    ),
  ];
  final homePrice = card.odds[0], awayPrice = card.odds[2];
  if (homePrice != null &&
      awayPrice != null &&
      homePrice >= myEvenOdds &&
      awayPrice >= myEvenOdds) {
    return MyRead(
      1,
      a,
      doubts,
      '竞彩主客都在 ${myEvenOdds.toStringAsFixed(1)} 倍以上，势均力敌，你倾向平局',
    );
  }
  if (price != null && price < myStrongOdds) {
    return MyRead(a, a, doubts, '竞彩 ${price.toStringAsFixed(2)}，你相信强队，跟次选');
  }
  final at = doubts.indexWhere((d) => d.lean == -1 || d.lean == 1);
  if (at < 0) {
    return MyRead(a, a, doubts, '六条都看不清，跟次选');
  }
  final decider = doubts[at];
  final seen = at == 0 ? '第一条' : '前 $at 条看不清，看到第 ${at + 1} 条';
  if (decider.lean == 1) {
    return MyRead(a, a, doubts, '$seen「${decider.name}」支持次选，跟次选', at);
  }
  final rejected = view.secondaryLabel == '二次剔除';
  return MyRead(
    rejected ? 2 - a : 1,
    a,
    doubts,
    '$seen「${decider.name}」反对次选，'
    '${rejected ? '平局已被二次剔除，改另一边' : '改平局'}',
    at,
  );
}
