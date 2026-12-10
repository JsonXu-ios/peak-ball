import 'observation_view.dart';

/// 测算本金：5000 万。
const double profitStake = 50000000;

/// 按 [profitStake] 计算各方向庄家盈亏。支持率和赔率原样使用（竞彩来自 vipc），
/// 不归一、不改写；与后端 bookmakerProfit 同一公式。
class ProfitBook {
  ProfitBook(List<double?> rawShares, this.odds, {bool perOutcome = false})
    : _perOutcome = perOutcome,
      shares =
          rawShares.length == odds.length &&
              rawShares.any((s) => s != null && s > 0) &&
              (perOutcome || rawShares.every(_validShare))
          ? [for (final s in rawShares) _validShare(s) ? s : null]
          : List.filled(odds.length, null);

  static bool _validShare(double? share) =>
      share != null && share >= 0 && share <= 100;
  final bool _perOutcome;
  final List<double?> shares;
  final List<double?> odds;

  bool get available =>
      odds.isNotEmpty &&
      shares.every((s) => s != null) &&
      odds.every((o) => o != null && o > 1);

  List<double?> get profits => List.generate(odds.length, (i) {
    final share = shares[i], price = odds[i];
    if (share == null ||
        price == null ||
        price <= 1 ||
        (!_perOutcome && !available)) {
      return null;
    }
    final profit = profitStake - profitStake * share / 100 * price;
    // Round individually settled payouts to cents before formatting the amount.
    return _perOutcome ? (profit * 100).roundToDouble() / 100 : profit;
  });

  List<double?> get rates =>
      profits.map((p) => p == null ? null : p / profitStake * 100).toList();

  /// 返还率（%）= 1 / Σ(1/赔率)；抽水 = 100 − 返还率。任一方向缺赔率时为 null。
  /// 资金按公平比例分布时，任何赛果庄家都净赚「抽水」这一部分。
  double? get payoutRate {
    if (odds.isEmpty || odds.any((o) => o == null || o <= 1)) return null;
    return 100 / odds.fold<double>(0, (sum, o) => sum + 1 / o!);
  }
}

/// frontendAnalysis.roiSimulation.markets
List<Json> roiMarkets(Json row) => array(
  object(object(row['frontendAnalysis'])['roiSimulation'])['markets'],
).map(object).toList();

Json? roiMarket(Json row, bool Function(Json m) test) =>
    roiMarkets(row).where(test).firstOrNull;

/// 市场各方向赔率（主/平/客）；oddsAvailable 不为 true 时全部为 null。
List<double?> marketOdds(Json? market) {
  final outcomes = array(market?['bookmakerByOutcome']).map(object);
  return [
    for (final direction in ['home', 'draw', 'away'])
      () {
        final o = outcomes.where((o) => o['outcome'] == direction).firstOrNull;
        final n = number(o?['odds']);
        return market?['oddsAvailable'] == true && n != null && n > 1
            ? n
            : null;
      }(),
  ];
}

/// 市场的支持率 × 赔率。
ProfitBook marketBook(Json? market, {bool perOutcome = false}) {
  final outcomes = array(market?['bookmakerByOutcome']).map(object);
  return ProfitBook(
    [
      for (final direction in ['home', 'draw', 'away'])
        number(
          outcomes
              .where((o) => o['outcome'] == direction)
              .firstOrNull?['retailShare'],
        ),
    ],
    marketOdds(market),
    perOutcome: perOutcome,
  );
}

/// 两边热度按即时水位结算，赔率 = 1 + 水位。
ProfitBook waterBook(dynamic rawHeat, Json line, {bool perOutcome = false}) {
  final heat = array(rawHeat);
  final water = array(line['latestOdds']);
  double? priceAt(int i) {
    final value = i < water.length ? number(water[i]) : null;
    return value != null && value > 0 ? 1 + value : null;
  }

  return ProfitBook(
    [for (var i = 0; i < 2; i++) i < heat.length ? number(heat[i]) : null],
    [priceAt(0), priceAt(1)],
    perOutcome: perOutcome,
  );
}

/// 公司欧赔（companyQuotes[key].euroOdds），[field] 为 latest 或 opening。
List<double?> companyEuroOdds(Json row, String key, [String field = 'latest']) {
  final quote = array(
    row['companyQuotes'],
  ).map(object).where((q) => q['key'] == key).firstOrNull;
  final values = array(object(quote?['euroOdds'])[field]);
  return [
    for (var i = 0; i < 3; i++)
      i < values.length && (number(values[i]) ?? 0) > 1
          ? number(values[i])
          : null,
  ];
}

/// 公司即时欧赔，缺时回退到 roiSimulation 中同公司已保存赔率。
List<double?> companyOdds(Json row, String key) {
  final latest = companyEuroOdds(row, key);
  final stored = marketOdds(
    roiMarket(row, (m) => m['key'] == key && m['simulated'] != true),
  );
  return [for (var i = 0; i < 3; i++) latest[i] ?? stored[i]];
}

typedef EuroQuote = ({String company, double? value});

/// 欧赔盈亏结算赔率：逐方向优先威廉，缺则 Bet365。
List<EuroQuote> euroSettlementQuotes(Json row) {
  final william = companyOdds(row, 'william'),
      bet365 = companyOdds(row, 'bet365');
  return [
    for (var i = 0; i < 3; i++)
      if (william[i] != null)
        (company: '威廉', value: william[i])
      else if (bet365[i] != null)
        (company: 'Bet365', value: bet365[i])
      else
        (company: '', value: null),
  ];
}
