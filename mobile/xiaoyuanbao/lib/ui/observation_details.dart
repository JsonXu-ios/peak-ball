import 'package:flutter/material.dart';
import '../data/pick_records.dart';
import '../models/observation_view.dart';
import '../models/profit_book.dart';
import '../models/temperament.dart';
import '../models/trend_vote.dart';

export '../models/profit_book.dart';

part 'profit_tree.dart';
part 'goals_tab.dart';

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
            ButtonSegment(value: 3, label: Text('结论')),
            ButtonSegment(value: 4, label: Text('性情')),
            ButtonSegment(value: 5, label: Text('球数')),
          ],
          selected: {_tab},
          showSelectedIcon: false,
          // 六个页签在窄屏上要挤在一行里，收紧左右留白。
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            visualDensity: VisualDensity.compact,
          ),
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        const SizedBox(height: 14),
        if (_tab == 0)
          ..._history()
        else if (_tab == 1)
          ..._quotes()
        else if (_tab == 2)
          ..._profits()
        else if (_tab == 3)
          ..._trends()
        else if (_tab == 4)
          ..._temperament()
        else
          ..._goals(),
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

  /// 性情：逆反率和一致性（算法见 models/temperament.dart）。只描述用户自己的选择。
  List<Widget> _temperament() {
    final all = Temperament(pickRecords);
    final situation = mySituation(widget.row);
    final same = all.inSituation(situation);
    final usual = Temperament.usual(same);
    final alternative = myRead(widget.row).alternative;
    final mine = pickRecords
        .where((r) => r.matchId == text(widget.row['matchId'], ''))
        .firstOrNull;
    String ratio(int a, int b) =>
        b == 0 ? '—' : '$a/$b（${(a / b * 100).round()}%）';
    String outcome(int action) => alternative == null
        ? pickActions[action]
        : '${pickActions[action]}（${outcomeLabels[action == 0
              ? alternative
              : action == 1
              ? 1
              : 2 - alternative]}）';
    Widget line(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 14, color: _ink, height: 1.4),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: strong ? const Color(0xFFB63646) : _ink,
            ),
          ),
        ],
      ),
    );
    final consistency = all.consistency;
    return [
      KeyedSubtree(
        key: const ValueKey('temperament-total'),
        child: _block('你的全部记录（${all.total} 场）', [
          line('逆反率：离开次选', ratio(all.left, all.total)),
          line('一致性：同样局面同样做法', ratio(consistency.same, consistency.total)),
          line('你选中', ratio(all.hits, all.settled)),
          line('这些场次一直选次选会中', ratio(all.alternativeHits, all.settled)),
        ]),
      ),
      KeyedSubtree(
        key: const ValueKey('temperament-situation'),
        child: _block('这场的局面', [
          if (situation == null)
            _note('这场没有次选（未入选平或缺均赔），不归入任何局面。')
          else ...[
            line(situation, '以前 ${same.length} 场'),
            if (same.isEmpty)
              _note('这种局面你还没有记录。')
            else ...[
              for (final (action, tally) in Temperament.tallies(same).indexed)
                if (tally.count > 0)
                  line(
                    '${outcome(action)}  ${tally.count} 场',
                    tally.settled == 0
                        ? '还没赛果'
                        : '中 ${tally.hits}/${tally.settled}',
                  ),
              line(
                '按以往，这场你多半会',
                usual == null ? '做法并列，说不准' : outcome(usual),
                strong: usual != null,
              ),
            ],
          ],
          if (mine != null)
            line(
              '这场你实际选了 ${outcomeLabels[mine.pick]}',
              !mine.settled ? '还没赛果' : (mine.hit ? '中' : '未中'),
            ),
        ]),
      ),
      _note(
        '这两个数说的是你自己，不是比赛。记录只有 ${all.total} 场，'
        '是你讲给我之后打包进来的，装新包才会更新。',
      ),
    ];
  }

  /// 按用户口述的选法预测「你大概会选」（规则见 models/trend_vote.dart 的 myRead）。
  Widget _myRead() {
    final read = myRead(widget.row);
    return KeyedSubtree(
      key: const ValueKey('my-read'),
      child: _block(
        '你大概会选 → ${read.pick == null ? '不买' : outcomeLabels[read.pick!]}',
        [
          for (final (index, doubt) in read.doubts.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 92,
                    child: Text(
                      doubt.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _ink,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      doubt.detail,
                      style: const TextStyle(
                        fontSize: 13,
                        color: _muted,
                        height: 1.4,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '${switch (doubt.lean) {
                        null => '—',
                        -1 => '反对',
                        1 => '支持',
                        _ => '看不清',
                      }}${index == read.at ? ' ◀定' : ''}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: index == read.at
                            ? const Color(0xFFB63646)
                            : _muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            read.alternative == null
                ? read.note
                : '次选 ${outcomeLabels[read.alternative!]}；${read.note}',
            style: const TextStyle(fontSize: 13, color: _ink, height: 1.4),
          ),
          const SizedBox(height: 4),
          const Text(
            '这是按你讲的选法推出来的，预测的是你的选择，不是赛果。',
            style: TextStyle(fontSize: 12, color: _muted, height: 1.4),
          ),
        ],
      ),
    );
  }

  /// 战绩 / 指数 / 盈亏 三条路线投票（规则见 models/trend_vote.dart）。
  List<Widget> _trends() {
    final decision = decideTrends(widget.row);
    final final_ = decision.outcomes;
    return [
      Container(
        key: const ValueKey('trend-final'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: final_.isEmpty
              ? const Color(0xFFF1F4F8)
              : const Color(0xFFFFF4E5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('最终投票', style: TextStyle(color: _muted, fontSize: 13)),
            const SizedBox(height: 4),
            Text(
              final_.isEmpty ? decision.note : decision.label,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: final_.isEmpty ? _muted : const Color(0xFFB63646),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                    for (final r in decision.routes)
                      '${r.name} ${r.result == null ? '—' : outcomeLabels[r.result!]}',
                  ].join('  ·  ') +
                  (final_.isEmpty ? '' : '  （${decision.note}）'),
              style: const TextStyle(color: _ink, fontSize: 14),
            ),
          ],
        ),
      ),
      _myRead(),
      for (final route in decision.routes)
        _block(
          '${route.name} → ${route.result == null ? '无结论' : outcomeLabels[route.result!]}',
          [
            for (final vote in route.votes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        vote.source,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        vote.detail,
                        style: const TextStyle(
                          fontSize: 13,
                          color: _muted,
                          height: 1.4,
                        ),
                      ),
                    ),
                    if (vote.outcome != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          outcomeLabels[vote.outcome!],
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1D5FA5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Text(
              route.note,
              style: const TextStyle(
                fontSize: 13,
                color: _ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      _note(
        '规则：战绩近$recentCount场+交锋近$headToHeadCount场（胜3平1负0）；指数与盈亏按票数，'
        '两方同票取第三方，否则剔除；最终三条路线一致出一个，两个不同出两个，三个都不同放弃。',
      ),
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

    final euroQuotes = <_PriceQuote>[
      for (final quote in euroSettlementQuotes(widget.row))
        (
          label: quote.value == null ? '欧赔' : '${quote.company}赔率',
          value: quote.value,
        ),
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

  ProfitBook _waterBook(
    dynamic rawHeat,
    Json line, {
    bool perOutcome = false,
  }) => waterBook(rawHeat, line, perOutcome: perOutcome);
  ProfitBook _book(Json? market, {bool perOutcome = false}) =>
      marketBook(market, perOutcome: perOutcome);
}
