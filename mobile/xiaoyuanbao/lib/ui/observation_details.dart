import 'package:flutter/material.dart';
import '../models/observation_view.dart';

part 'profit_tree.dart';

const _ink = Color(0xFF142B4B);
const _muted = Color(0xFF697B92);

class ObservationDetails extends StatefulWidget {
  const ObservationDetails({super.key, required this.row});
  final Json row;
  @override
  State<ObservationDetails> createState() => _ObservationDetailsState();
}

class _ObservationDetailsState extends State<ObservationDetails> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('战绩')),
            ButtonSegment(value: 1, label: Text('指数')),
            ButtonSegment(value: 2, label: Text('盈亏')),
          ],
          selected: {_tab},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        const SizedBox(height: 14),
        if (_tab == 0)
          ..._history()
        else if (_tab == 1)
          ..._quotes()
        else
          ..._profits(),
      ],
    ),
  );

  Widget _note(String content) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      content,
      style: const TextStyle(fontSize: 13, color: _muted, height: 1.6),
    ),
  );
  Widget _block(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFFE6EBF3)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );

  Widget _table(List<List<String>> rows) => Table(
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    columnWidths: const {0: FlexColumnWidth(1.15)},
    children: rows
        .asMap()
        .entries
        .map(
          (entry) => TableRow(
            decoration: BoxDecoration(
              color: entry.key == 0 ? const Color(0xFFF3F6FB) : Colors.white,
              border: const Border(
                bottom: BorderSide(color: Color(0xFFEEF1F6)),
              ),
            ),
            children: entry.value.asMap().entries.map((cell) {
              final tone = cell.key == 0 || entry.key == 0 ? _muted : _ink;
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 3,
                  vertical: 10,
                ),
                child: Text(
                  cell.value,
                  textAlign: cell.key == 0 ? TextAlign.left : TextAlign.center,

                  style: TextStyle(
                    fontSize: 13,
                    color: tone,
                    height: 1.4,
                    fontWeight: cell.key > 0 && entry.key > 0
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              );
            }).toList(),
          ),
        )
        .toList(),
  );

  List<Widget> _history() {
    final row = widget.row, view = ObservationView(row);
    return [
      _note('仅使用该场开赛前已完赛的战绩；日期按北京时间显示。'),
      _block(
        view.cupStanding(true).isNotEmpty || view.cupStanding(false).isNotEmpty
            ? '杯赛积分与赛程'
            : '联赛排名与赛程',
        [
          _table([
            ['球队', '排名', '已赛', '积分'],
            for (final home in [true, false])
              [
                home ? '主队' : '客队',
                text(view.standing(home)['rank']),
                text(view.standing(home)['game']),
                text(view.standingPoints(home)),
              ],
          ]),
          const SizedBox(height: 10),
          _note('取本场保存的杯赛积分榜或联赛总榜。缺项显示「—」。'),
        ],
      ),
      for (final section in [
        ('homeRecent', '${text(row['home'])} · 近10场'),
        ('awayRecent', '${text(row['guest'])} · 近10场'),
        ('headToHead', '双方历史交锋'),
      ])
        _historySection(
          section.$2,
          object(row[section.$1]),
          text(row[section.$1 == 'awayRecent' ? 'guest' : 'home'], ''),
          headToHead: section.$1 == 'headToHead',
        ),
    ];
  }

  Widget _historySection(
    String title,
    Json history,
    String team, {
    required bool headToHead,
  }) {
    final matches = array(history['matches']).map(object).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE6EBF3)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        key: PageStorageKey('${widget.row["matchId"]}/$title'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            color: _ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (number(history['sample']) ?? 0) > 0
                  ? '${history['sample']}场 · ${history['draws']}平'
                  : '暂无有效记录',
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
            if (matches.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                headToHead ? '近 → 远 · 以$team为准' : '近 → 远',
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                // The parent tile stores a bool; this child stores a scroll offset.
                key: const PageStorageKey<String>('form-strip-offset'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final match in matches)
                      Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: _resultBadge(historyResult(match, team)),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
        children: matches.isEmpty
            ? [_note('暂无有效历史明细。')]
            : matches
                  .map(
                    (m) => Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0xFFEEF1F6)),
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Text(
                                text(m['date']),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: _muted,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  text(m['league']),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: _muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  text(m['home']),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: _ink,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Text(
                                  '${text(m['homeScore'])} : ${text(m['awayScore'])}',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: m['homeScore'] == m['awayScore']
                                        ? const Color(0xFF168263)
                                        : _ink,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  text(m['guest']),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: _ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
      ),
    );
  }

  Widget _resultBadge(String label) {
    final (background, foreground) = switch (label) {
      '胜' => (const Color(0xFFDCF3E9), const Color(0xFF126747)),
      '平' => (const Color(0xFFFFF0CC), const Color(0xFF81560B)),
      '负' => (const Color(0xFFFCE3E5), const Color(0xFF9F3441)),
      _ => (const Color(0xFFEDF0F5), _muted),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: foreground,
          ),
        ),
      ),
    );
  }

  List<String> _triple(dynamic value) {
    final values = array(value);
    return List.generate(3, (i) => i < values.length ? text(values[i]) : '—');
  }

  List<Widget> _quotes() {
    final row = widget.row,
        view = ObservationView(row),
        analysis = object(row['frontendAnalysis']);
    final stages = array(analysis['comparisonStages']).map(object).toList();
    Json stage(String key) =>
        stages.where((s) => s['key'] == key).firstOrNull ?? {};
    final companies = array(row['companyQuotes']).map(object).toList();
    if (companies.isEmpty) {
      companies.add({
        'name': text(object(row['euroOdds'])['company'], '已保存公司指数'),
        'euroOdds': row['euroOdds'],
        'asianHandicap': row['asianHandicap'],
        'goalsLine': row['goalsLine'],
      });
    }
    return [
      _note('即时盘为最近一次同步的最后已保存报价，缺报价显示“—”。'),
      _block('平均欧赔', [
        _table([
          ['阶段', '主胜', '平局', '客胜'],
          ['初盘', ..._triple(stage('opening')['average'])],
          [
            '即时',
            ..._triple(
              stage('latest')['average'] ??
                  view.average.map((v) => v?.toStringAsFixed(2)).toList(),
            ),
          ],
        ]),
      ]),
      _block('页面盘口', [
        ..._line('亚洲让球', object(row['asianHandicap']), false),
        ..._line('大小球', object(row['goalsLine']), true),
      ]),
      for (final company in companies)
        _block(text(company['name'], '公司指数'), [
          _table([
            ['欧赔', '主胜', '平局', '客胜'],
            ['初盘', ..._triple(object(company['euroOdds'])['opening'])],
            ['即时', ..._triple(object(company['euroOdds'])['latest'])],
          ]),
          const SizedBox(height: 12),
          ..._line('亚洲让球', object(company['asianHandicap']), false),
          ..._line('大小球', object(company['goalsLine']), true),
        ]),
      for (final item in stages)
        _block('${text(item['label'])} · 指数比较', [
          for (final metric in [
            ('kelly', '凯利指数'),
            ('ticai', '威廉−体彩'),
            ('williamAverage', '威廉−均赔'),
          ]) ...[
            Text(
              metric.$2,
              style: const TextStyle(
                fontSize: 14,
                color: _ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            if (object(item[metric.$1])['available'] == true)
              _table([
                ['方向', '胜', '平', '负'],
                [
                  '差值 / 指数',
                  ..._triple(
                    array(
                      object(item[metric.$1])['values'],
                    ).map((v) => decimal(v)).toList(),
                  ),
                ],
              ])
            else
              _note(text(object(item[metric.$1])['reason'], '暂无有效指数')),
            const SizedBox(height: 12),
          ],
        ]),
    ];
  }

  List<Widget> _line(String title, Json line, bool goals) {
    List<String> row(String phase, String label) {
      final water = array(line['${phase}Odds']);
      return [
        label,
        water.isNotEmpty ? text(water[0]) : '—',
        text(line[phase]),
        water.length > 1 ? text(water[1]) : '—',
      ];
    }

    return [
      Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: _ink,
        ),
      ),
      const SizedBox(height: 7),
      if (line.isEmpty || line['source'] == 'missing')
        _note('暂无已采集盘口')
      else if (line['source'] == 'history_moneys')
        _note('历史盘口 ${text(line['historical'])}，不作即时盘')
      else ...[
        _table([
          ['阶段', goals ? '大水' : '主水', '盘口', goals ? '小水' : '客水'],
          row('opening', '初盘'),
          row('latest', '即时'),
        ]),
        const SizedBox(height: 7),
        _note(text(line['company'], '已保存盘口')),
      ],
    ];
  }

  /// 各市场统一按 [profitStake] 本金测算庄家盈亏。
  List<Widget> _profits() {
    final analysis = object(widget.row['frontendAnalysis']);
    final markets = array(
      object(analysis['roiSimulation'])['markets'],
    ).map(object).toList();
    Json? market(bool Function(Json m) test) => markets.where(test).firstOrNull;
    final official = market(
      (m) => m['key'] == 'sporttery' && m['simulated'] != true,
    );
    // 竞彩让球：vipc 竞彩让球支持率 × 让球指数，原样使用。
    final sportteryHandicap = market(
      (m) => m['key'] == 'sportteryRqspf' && m['simulated'] != true,
    );
    final goal = text(sportteryHandicap?['goal'], '');
    // 让球投注热度：亚盘让球的主/客热度（与 H5「投注热度 亚盘」同一组数据），
    // 按亚盘即时水位结算，赔率 = 1 + 水位，按赢盘全赢计（走盘/赢半不细分）。
    final asian = object(widget.row['asianHandicap']);
    final line = text(asian['latest'], text(analysis['yapanpankou2'], ''));
    final heat = _waterBook(analysis['yapantouzhu'], asian);
    final goals = object(widget.row['goalsLine']);
    final goalsLine = text(goals['latest'], '');
    final totalsBook = _waterBook(
      analysis['qiushutouzhu'],
      goals,
      perOutcome: true,
    );

    List<_PriceQuote> prices(String label, List<double?> odds) => [
      for (final value in odds) (label: label, value: value),
    ];

    List<double?> companyOdds(String key) {
      final latest = _latestCompanyOdds(key);
      final stored = _odds(
        market((m) => m['key'] == key && m['simulated'] != true),
      );
      return [for (var i = 0; i < 3; i++) latest[i] ?? stored[i]];
    }

    final william = companyOdds('william'), bet365 = companyOdds('bet365');
    final euroQuotes = <_PriceQuote>[
      for (var i = 0; i < 3; i++)
        if (william[i] != null)
          (label: '威廉赔率', value: william[i])
        else if (bet365[i] != null)
          (label: 'Bet365赔率', value: bet365[i])
        else
          (label: '欧赔', value: null),
    ];
    final cardValues = sportteryCardValues(widget.row);
    final officialPrices = cardValues.odds;
    final euroPrices = [for (final quote in euroQuotes) quote.value];
    final simulatedShares = cardValues.simulatedShares;
    final officialBook = ProfitBook(
      _book(official, perOutcome: true).shares,
      officialPrices,
      perOutcome: true,
    );
    final euroBook = ProfitBook(
      ObservationView(widget.row).probabilities,
      euroPrices,
      perOutcome: true,
    );
    final handicapBook = _book(sportteryHandicap);
    final groups = <_MarketGroup>[
      (
        name: '胜平负',
        labels: ['主胜', '平局', '客胜'],
        rows: [
          (
            source: '竞彩盈亏',
            shareLabel: '竞彩支持率',
            book: officialBook,
            comparison: ProfitBook(
              simulatedShares,
              officialPrices,
              perOutcome: true,
            ),
            quotes: prices('竞彩赔率', officialPrices),
          ),
          (
            source: '欧赔盈亏',
            shareLabel: '隐含概率',
            book: euroBook,
            comparison: ProfitBook(
              simulatedShares,
              euroPrices,
              perOutcome: true,
            ),
            quotes: euroQuotes,
          ),
        ],
      ),
      (
        name: goal.isEmpty ? '竞彩让球' : '竞彩让球（主队 $goal）',
        labels: ['让胜', '让平', '让负'],
        rows: [
          (
            source: '让球盈亏',
            shareLabel: '支持率',
            book: handicapBook,
            comparison: null,
            quotes: prices('让球赔率', handicapBook.odds),
          ),
        ],
      ),
      (
        name: line.isEmpty ? '亚盘' : '亚盘（$line）',
        labels: ['主队赢盘', '客队赢盘'],
        rows: [
          (
            source: '亚盘热度',
            shareLabel: '热度',
            book: heat,
            comparison: null,
            quotes: prices('亚盘赔率', heat.odds),
          ),
        ],
      ),
      (
        name: goalsLine.isEmpty ? '大小球投注盈亏' : '大小球投注盈亏（$goalsLine）',
        labels: ['大球全赢', '小球全赢'],
        rows: [
          (
            source: '大小球盈亏',
            shareLabel: '投注热度',
            book: totalsBook,
            comparison: null,
            quotes: prices('大小球赔率', totalsBook.odds),
          ),
        ],
      ),
    ];
    return [_ProfitTree(groups: groups)];
  }

  ProfitBook _waterBook(dynamic rawHeat, Json line, {bool perOutcome = false}) {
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

  List<double?> _latestCompanyOdds(String key) {
    final quote = array(
      widget.row['companyQuotes'],
    ).map(object).where((q) => q['key'] == key).firstOrNull;
    final latest = array(object(quote?['euroOdds'])['latest']);
    return [
      for (var i = 0; i < 3; i++)
        i < latest.length && (number(latest[i]) ?? 0) > 1
            ? number(latest[i])
            : null,
    ];
  }

  List<double?> _odds(Json? market) {
    final outcomes = array(market?['bookmakerByOutcome']).map(object);
    return [
      for (final direction in ['home', 'draw', 'away'])
        () {
          final o = outcomes
              .where((o) => o['outcome'] == direction)
              .firstOrNull;
          final n = number(o?['odds']);
          return market?['oddsAvailable'] == true && n != null && n > 1
              ? n
              : null;
        }(),
    ];
  }

  ProfitBook _book(Json? market, {bool perOutcome = false}) {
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
      _odds(market),
      perOutcome: perOutcome,
    );
  }
}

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
}
