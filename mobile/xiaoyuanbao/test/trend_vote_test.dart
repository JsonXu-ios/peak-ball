import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaoyuanbao/data/pick_records.dart';
import 'package:xiaoyuanbao/models/observation_view.dart';
import 'package:xiaoyuanbao/models/profit_book.dart';
import 'package:xiaoyuanbao/models/temperament.dart';
import 'package:xiaoyuanbao/models/trend_vote.dart';

TrendVote v(int? o) => TrendVote('x', o, '');

void main() {
  test('tally: most votes, two-way tie takes the third, else excluded', () {
    expect(tally([v(0), v(0), v(1)]).result, 0);
    expect(tally([v(0), v(0), v(1), v(1), v(2)]).result, 2);
    expect(tally([v(0), v(0), v(1), v(1)]).result, isNull);
    expect(tally([v(0), v(1), v(2)]).result, isNull);
    expect(tally([v(null)]).result, isNull);
  });

  test('movement: draw drop first, then home up/away down, else lowest', () {
    expect(movementVote('w', [2.0, 3.4, 3.6], [2.1, 3.3, 3.4]).outcome, 1);
    expect(movementVote('w', [2.0, 3.4, 3.6], [2.1, 3.4, 3.4]).outcome, 2);
    expect(movementVote('w', [2.0, 3.4, 3.6], [1.9, 3.5, 3.8]).outcome, 0);
    expect(movementVote('w', [2.0, 3.4, 3.6], [2.0, 3.4, 3.6]).outcome, 0);
    expect(movementVote('w', [null, null, null], [3.0, 3.2, 2.2]).outcome, 2);
  });

  test('book: drop simulated loss > 6%, pick the best simulated remainder', () {
    // 模拟：主胜亏 20%，平赚 30%，客赚 10%；真实三方都赚，最大在客（但模拟 +10% 不算小）
    final real = ProfitBook([40, 25, 35], [1.9, 3.4, 2.4], perOutcome: true);
    final sim = ProfitBook(
      [63.2, 20.6, 37.5],
      [1.9, 3.4, 2.4],
      perOutcome: true,
    );
    expect(sim.rates[0]! < -6, isTrue);
    expect(bookVote('竞彩', real, sim).outcome, 1);
  });

  test('book: real big profit with small simulated result picks real', () {
    final real = ProfitBook([60, 10, 30], [1.6, 4.0, 5.0], perOutcome: true);
    // 平局：真实 +60%，模拟 +4%
    final sim = ProfitBook([40, 24, 15], [1.6, 4.0, 5.0], perOutcome: true);
    expect(bookVote('竞彩', real, sim).outcome, 1);
  });

  test('record route sums recent form and head-to-head', () {
    Json m(String r) => {'result': r};
    final row = {
      'homeRecent': {
        'matches': [m('win'), m('win'), m('draw'), m('loss')],
      },
      'awayRecent': {
        'matches': [m('loss'), m('draw'), m('win')],
      },
      'headToHead': {
        'matches': [m('loss'), m('loss'), m('draw')],
      },
    };
    // 主 3+3+1=7，交锋 平1 → 8；客 0+1+3=4，交锋 3+3+1 → 11
    expect(recordRoute(row).result, 2);
  });

  test('tightening switch keeps only high draw scores and is reversible', () {
    Json row(double score) => {
      'jingcaiId': '',
      'nonSportterySignal': {'state': 'selected', 'score': score},
    };
    addTearDown(() => tightenDrawSelection = false);
    expect(ObservationView(row(0.20)).selected, isTrue);
    tightenDrawSelection = true;
    expect(ObservationView(row(0.20)).selected, isFalse);
    expect(ObservationView(row(0.20)).primaryLabel, '收缩未入选');
    expect(ObservationView(row(0.30)).selected, isTrue);
    tightenDrawSelection = false;
    expect(ObservationView(row(0.20)).selected, isTrue);
  });

  test('final vote gives one outcome at most', () {
    Json m(String r) => {'result': r};
    // 只有战绩路线有数据（主队占优）；指数路线缺威廉和 Bet365 → 整场剔除
    final row = {
      'homeRecent': {
        'matches': [m('win'), m('win'), m('win')],
      },
      'awayRecent': {
        'matches': [m('loss'), m('loss'), m('loss')],
      },
    };
    expect(decideTrends(row).outcomes.length, lessThanOrEqualTo(1));
    expect(trendSummary(row)['rule'], trendRule);
  });

  test('my read: follows the second choice unless three doubts pile up', () {
    Json row(List<double> sporttery, List<int> simulated) => {
      'jingcaiId': '',
      'nonSportterySignal': {'state': 'selected', 'score': 0.4},
      'frontendAnalysis': {
        'averageEuroOdds': [2.0, 3.4, 3.6],
        'roiSimulation': {
          'markets': [
            {
              'key': 'sportterySim',
              'simulated': true,
              'retailDistribution': {
                'home': simulated[0],
                'draw': simulated[1],
                'away': simulated[2],
              },
            },
          ],
        },
      },
      'companyQuotes': [
        {
          'key': 'sporttery',
          'euroOdds': {'latest': sporttery},
        },
        {
          'key': 'william',
          'euroOdds': {
            'latest': [2.15, 3.5, 3.0],
          },
        },
      ],
    };
    // 次选主胜：威廉−体彩 +0.21、竞彩 1.94 < 2、模拟 67%、两家都亏 → 4 条疑点，改平
    final doubted = myRead(row([1.94, 3.2, 3.21], [67, 21, 12]));
    expect(doubted.alternative, 0);
    expect(doubted.count, 4);
    expect(doubted.pick, 1);
    // 按优先级：第一条盈亏就看得清，由它定
    expect(doubted.doubts.first.name, '盈亏');
    expect(doubted.doubts.first.lean, -1);
    expect(doubted.at, 0);
    // 竞彩 2.1、模拟 40%：只有威廉−体彩 1 条疑点，跟次选
    final calm = myRead(row([2.1, 3.2, 3.4], [40, 30, 30]));
    expect(calm.count, 1);
    expect(calm.pick, 0);
    // 竞彩 1.55 的强队：疑点再多也跟次选
    final strong = myRead(row([1.55, 3.9, 4.1], [81, 11, 8]));
    expect(strong.count, greaterThanOrEqualTo(3));
    expect(strong.pick, 0);
    // 主客都在 2.2 倍以上：势均力敌，选平
    expect(myRead(row([2.28, 3.1, 2.65], [37, 28, 35])).pick, 1);
    // 没有入选平：不买
    expect(myRead({'jingcaiId': ''}).pick, isNull);
  });

  test('temperament: contrarian rate and consistency', () {
    const rows = [
      PickRecord('1', 'd', 'a', 'A', 0, 0, 0), // 跟次选，中
      PickRecord('2', 'd', 'b', 'A', 0, 1, 0), // 改平，未中
      PickRecord('3', 'd', 'c', 'A', 2, 1, 1), // 改平，中
      PickRecord('4', 'd', 'd', 'B', 2, 0, null), // 改另一边，未出结果
    ];
    final t = Temperament(rows);
    expect(t.left, 3);
    expect(t.contrarianRate, 0.75);
    expect(t.settled, 3);
    expect(t.hits, 2);
    expect(t.alternativeHits, 2);
    // 只有 A 局面有两场以上：改平 2 / 3
    expect(t.consistency, (same: 2, total: 3));
    expect(Temperament.usual(t.inSituation('A')), 1);
    expect(Temperament.usual(t.inSituation('none')), isNull);
    expect(Temperament.usual([rows[0], rows[1]]), isNull); // 并列
    expect(mySituation({'jingcaiId': ''}), isNull);
    // 内置记录和 pick_stats.md 对得上
    final mine = Temperament(pickRecords);
    expect(mine.total, greaterThanOrEqualTo(14));
    expect(mine.left <= mine.total, isTrue);
  });

  // 回测：TREND_BACKTEST=<观察页导出 json> TREND_OUT=<输出 jsonl>
  test('backtest dump', () async {
    final input = Platform.environment['TREND_BACKTEST'];
    final out = Platform.environment['TREND_OUT'];
    if (input == null || out == null) return;
    final rows = (jsonDecode(File(input).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final sink = File(out).openWrite();
    for (final row in rows) {
      final d = decideTrends(row);
      sink.writeln(
        jsonEncode({
          'matchId': row['matchId'],
          'date': text(row['date'], '').substring(0, 10),
          'jc': text(row['jingcaiId'], '').isNotEmpty,
          'routes': [for (final r in d.routes) r.result],
          'votes': {
            for (final r in d.routes)
              r.name: {for (final v in r.votes) v.source: v.outcome},
          },
          'final': d.outcomes,
          'my': myRead(row).pick,
          'myDoubts': myRead(row).count,
          'myNote': myRead(row).note,
          'myAt': myRead(row).at,
          'selected': ObservationView(row).selected,
          'myDetail': [
            for (final d in myRead(row).doubts) [d.name, d.lean, d.detail],
          ],
          'name': '${row['home']} vs ${row['guest']}',
          'note': d.note,
          'average': ObservationView(row).average,
          'confirmed': ObservationView(row).confirmed,
          'home': row['homeScore'],
          'away': row['awayScore'],
        }),
      );
    }
    await sink.close();
  });
}
