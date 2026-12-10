import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiaoyuanbao/data/offline_repository.dart';
import 'package:xiaoyuanbao/main.dart';
import 'package:xiaoyuanbao/models/observation_view.dart';
import 'package:xiaoyuanbao/ui/observation_page.dart';
import 'package:xiaoyuanbao/ui/observation_details.dart';

Json fixture({bool confirmed = true, int home = 1, int away = 2}) => {
  'matchId': 'ui-fixture',
  'jingcaiId': '周六 004',
  'date': day(beijingNow()),
  'matchTime': '${day(beijingNow())}T09:00:00Z',
  'league': '澳超',
  'home': '布里斯班狮吼',
  'guest': '悉尼FC',
  'homeLogo': '/footballimg/661f8dc1f91b940012592482',
  'guestLogo': '/footballimg/61c590f1b3c0c30012ed7153',
  'settled': confirmed,
  'regulationSettled': confirmed,
  'homeScore': home,
  'awayScore': away,
  'displayState': confirmed ? '完赛' : '未开赛',
  'frozenDrawSignal': {
    'state': 'selected',
    'selectionVersion': 'jc-h2h-required-v1',
    'minimumHeadToHead': 1,
    'headToHeadSample': 4,
    'modelVersion': 'test-v1',
  },
  'secondaryDecision': {
    'reason': '有效交锋与赔率满足二次筛选',
    'version': 'secondary-v4-h2h-required',
    'threshold': .225,
    'minimumHeadToHead': 1,
    'headToHeadSample': 4,
    'decision': 'retained',
  },
  'scoreRecommendation': {
    'version': 'draw-score-dynamic-v2',
    'state': 'recommended',
    'scores': [
      {'home': 1, 'away': 1},
      {'home': 0, 'away': 0},
    ],
    'reason': '基于历史进球与盘口',
  },
  'goalsLine': {
    'latest': '三球半/四球',
    'openingOdds': ['0.95', '0.85'],
    'latestOdds': ['1.25', '0.63'],
  },
  'asianHandicap': {
    'source': 'odds_moneys',
    'company': '澳门',
    'latest': '半球',
    'latestOdds': [0.9, 0.95],
  },
  'goalIndicators': {
    'tendency': '小球',
    'historyAverage': 3.13,
    'recentAverage': 2.4,
    'combinedAverage': 2.62,
    'teamTotals': [7, 3, 5, 2, 6, 8],
    'teamAverages': [1.4, 1.0, 1.2, 1.6, 2, -1],
    'pressure': [34.7, 65.3],
    'bands': {
      'under': {'home': 1, 'guest': 0},
      'main': {'home': 1.33, 'guest': 1.05},
      'over': {'home': 2, 'guest': 2},
    },
    'zeroGoalAdvice': '',
    'balanceSignal': 'under',
    'balanceRows': [
      {'label': '2.5均衡值', 'value': '测算2.54，中轴2.5', 'tone': 'normal'},
      {'label': '回归小球警示', 'value': '整体高于2.5，优先防回落到小球。', 'tone': 'red'},
    ],
    'bookmaker': {
      'goal': {'label': '2球以内', 'total': 2, 'tone': 'red'},
      'score': '1:0',
      'secondaryScore': '1:1',
    },
    'platform': {
      'goal': {'label': '3球左右', 'total': 3, 'tone': 'green'},
      'score': '2:1',
      'secondaryScore': '1:1',
    },
    'evil': {
      'line': 2.5,
      'prediction': {
        'underGoal': '小2.5',
        'overGoal': '追大2.5',
        'underTotalText': '2球',
        'overTotalText': '4球',
        'underScore': '1:1',
        'overScore': '2:2',
        'firstPick': '小球组：小2.5 / 2球 / 1:1',
        'mainPick': '追大组：追大2.5 / 4球 / 2:2',
        'reversePick': '小球组：小2.5 / 2球 / 1:1',
        'mainReason': '原始盘2.75，结算按2.5；一推先小，二推大球。',
      },
      'scores': {
        'over': 64,
        'under': 63,
        'steps': [
          {
            'label': '基础分',
            'detail': '大小球从50:50开始',
            'overScore': 50,
            'underScore': 50,
          },
          {
            'label': '回归修正',
            'detail': '小球信号进入主推评分',
            'overScore': 50,
            'underScore': 62,
          },
        ],
      },
      'inputs': [
        {'label': '大小球盘口', 'value': '2.75 → 2.5', 'detail': ''},
      ],
    },
  },
  'frontendAnalysis': {
    'averageEuroOdds': [2.05, 3.4, 3.25],
    'winProbability': 46.2,
    'drawProbability': 28.1,
    'loseProbability': 25.7,
    'yapantouzhu': [62.5, 37.5],
    'qiushutouzhu': [34.7, 65.3, 1.5, 2.6],
    'qiushupankou2': 2.5,
    'roiSimulation': {
      'totalStake': 50000000,
      'markets': [
        {
          'key': 'sportterySim',
          'simulated': true,
          'oddsAvailable': true,
          'bookmakerByOutcome': [
            for (final row in [('home', 60), ('draw', 20), ('away', 20)])
              {'outcome': row.$1, 'retailShare': row.$2, 'odds': 4.0},
          ],
        },
        {
          'key': 'sporttery',
          'name': '竞彩胜平负',
          'simulated': false,
          'oddsAvailable': true,
          'bookmakerByOutcome': [
            {
              'outcome': 'home',
              'retailShare': 55.1,
              'odds': 1.9,
              'available': true,
              'bookmakerProfit': -2345000,
              'officialProfitRate': -4.7,
            },
            {
              'outcome': 'draw',
              'retailShare': 22.2,
              'odds': 3.45,
              'available': true,
              'bookmakerProfit': 11705000,
              'officialProfitRate': 23.4,
            },
            {
              'outcome': 'away',
              'retailShare': 22.7,
              'odds': 3.1,
              'available': true,
              'bookmakerProfit': 14815000,
              'officialProfitRate': 29.6,
            },
          ],
        },
      ],
    },
  },
  'totalsPrediction': {
    'modelVersion': 'totals-test',
    'state': 'recommended',
    'direction': 'over',
    'line': 2.75,
    'overWater': .9,
    'underWater': .9,
  },
  'companyQuotes': [
    {
      'key': 'william',
      'name': '威廉',
      'euroOdds': {
        'latest': ['2.05', '3.40', '3.25'],
        'opening': ['2.10', '3.30', '3.25'],
      },
    },
    {
      'key': 'sporttery',
      'name': '竞彩',
      'euroOdds': {
        'latest': ['1.90', '3.45', '3.10'],
      },
    },
  ],
  'homeRecent': {
    'sample': 10,
    'draws': 3,
    'matches': [
      {
        'date': '2026-11-14',
        'league': '澳超',
        'home': '布里斯班狮吼',
        'guest': '西悉尼流浪者',
        'homeScore': 1,
        'awayScore': 1,
      },
    ],
  },
  'awayRecent': {'sample': 10, 'draws': 2},
  'headToHead': {'sample': 4, 'draws': 2},
  'history': {
    'leagueSummary': {
      'home': {
        'all': {'rank': 4, 'game': 5, 'point': '15'},
      },
      'guest': {
        'all': {'rank': 3, 'game': 5, 'point': 0},
      },
    },
  },
};

class FakeRepository extends ObservationRepository {
  FakeRepository(this.matches);
  int detailReads = 0;
  Json? fullRecord;
  bool failDetails = false;
  @override
  String? logoProgress;
  @override
  Future<Uint8List?> teamLogo(String source) async => _testLogos.putIfAbsent(
    source,
    () => File('../../public$source').readAsBytesSync(),
  );
  final _testLogos = <String, Uint8List>{};
  @override
  List<Json> matches;
  @override
  String serverUrl = 'http://192.168.1.10:28080';
  @override
  bool isSyncing = false;
  @override
  int completed = 0;
  @override
  int total = 0;
  @override
  String? lastError;
  @override
  DateTime? lastSync = DateTime.utc(2026, 11, 21, 9, 30);
  @override
  String? modelVersion = 'test-v1';
  @override
  Future<void> setServer(String input) async {
    serverUrl = input;
    notifyListeners();
  }

  @override
  Future<void> sync() async {
    notifyListeners();
  }

  @override
  void cancelSync() {
    isSyncing = false;
    notifyListeners();
  }

  @override
  Future<Json?> matchDetails(String id) async {
    detailReads++;
    if (failDetails) throw StateError('缓存读取测试失败');
    return fullRecord ??
        matches.where((row) => row['matchId'] == id).firstOrNull;
  }
}

Future<void> capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final target = File('../../reports/app-refresh/$name.png');
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('VIPC cup points and games remain available without a ranking', () {
    final view = ObservationView({
      'home': '甲',
      'guest': '乙',
      'history': {
        'leagueSummary': {
          'cupRank': [
            {'teamName': '乙', 'game': '4', 'point': '0'},
            {'teamName': '甲', 'game': '4', 'point': '10'},
          ],
        },
      },
    });
    expect(view.standingPoints(true), 10);
    expect(view.standingPoints(false), 0);
    expect(view.standing(true)['game'], '4');
    expect(view.standing(true)['rank'], isNull);
  });

  test(
    'standings and form keep the team perspective and preserve zero and deductions',
    () {
      final match = {
        'home': '甲',
        'guest': '乙',
        'history': {
          'leagueSummary': {
            'home': {
              'all': {'point': '-2', 'score': 12},
            },
            'guest': {
              'all': {'rank': 3},
            },
          },
          'rankData': {
            'total': [
              {'name': '乙', 'rank': 3, 'totalScore': 0},
            ],
            'guest': [
              {'name': '乙', 'rank': 2, 'totalScore': 7},
            ],
          },
        },
      };
      final view = ObservationView(match);
      expect(view.standingPoints(true), -2);
      expect(view.standingPoints(false), 0);
      expect(
        ObservationView({
          'guest': '丙',
          'history': match['history'],
        }).standingPoints(false),
        isNull,
      );
      final awayWin = {
        'home': '甲',
        'guest': '乙',
        'homeScore': 0,
        'awayScore': 1,
      };
      expect(historyResult(awayWin, '乙'), '胜');
      expect(historyResult(awayWin, '甲'), '负');
      expect(historyResult({...awayWin, 'awayScore': 0}, '乙'), '平');
      expect(historyResult({'result': 'win'}, '乙'), '胜');
      expect(historyResult({'venue': 'away'}, '乙'), '—');
    },
  );
  setUpAll(() async {
    final font = File('C:/Windows/Fonts/msyh.ttc');
    if (font.existsSync()) {
      final loader = FontLoader('UiTestChinese')
        ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
      await loader.load();
    }
    final icons = File(
      'D:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await loader.load();
    }
  });

  Future<void> mount(
    WidgetTester tester,
    FakeRepository repo,
    double width,
    GlobalKey boundary, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      for (final source
          in repo.matches
              .expand((m) => [m['homeLogo'], m['guestLogo']])
              .whereType<String>()
              .toSet()) {
        final bytes = await repo.teamLogo(source);
        if (bytes == null) continue;
        await precacheImage(
          ResizeImage.resizeIfNeeded(128, null, MemoryImage(bytes)),
          tester.element(find.byType(SizedBox).last),
        );
      }
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: yuanbaoTheme().copyWith(
            textTheme: yuanbaoTheme().textTheme.apply(
              fontFamily: 'UiTestChinese',
            ),
          ),
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ObservationPage(repository: repo),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/images/logo.png'),
        tester.element(find.byType(ObservationPage)),
      );
    });
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 390.0]) {
    testWidgets('offline page, card and details fit $width', (tester) async {
      final boundary = GlobalKey();
      final repo = FakeRepository([
        fixture()
          ..['singleSpf'] = true
          ..['trend'] = {
            'outcomes': [0],
            'note': '两条路线相同',
          },
      ]);
      await mount(tester, repo, width, boundary);
      expect(find.textContaining('投票 主胜'), findsOneWidget);
      expect(find.text('胜平负单关'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text('小元宝'), findsOneWidget);
      expect(find.text('本地已缓存 1 场'), findsOneWidget);
      expect(find.bySemanticsLabel('布里斯班狮吼队徽'), findsOneWidget);
      expect(find.bySemanticsLabel('悉尼FC队徽'), findsOneWidget);
      for (final name in ['布里斯班狮吼', '悉尼FC']) {
        final badge = find.byWidgetPredicate(
          (w) => w is Image && w.semanticLabel == '$name队徽',
        );
        expect(
          tester
              .widget<RawImage>(
                find.descendant(of: badge, matching: find.byType(RawImage)),
              )
              .image,
          isNotNull,
        );
      }
      expect(
        repo.detailReads,
        0,
        reason: 'Do not decode full cached rows for cards',
      );
      await capture(tester, boundary, 'home-${width.toInt()}');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -510));
      await tester.pumpAndSettle();
      final table = find.ancestor(
        of: find.text('威廉−体彩'),
        matching: find.byType(Table),
      );
      final rowPositions = ['威廉−体彩', '竞彩赔率', '模拟支持率']
          .map(
            (l) => tester
                .getTopLeft(find.descendant(of: table, matching: find.text(l)))
                .dy,
          )
          .toList();
      expect(rowPositions[0], lessThan(rowPositions[1]));
      expect(rowPositions[1], lessThan(rowPositions[2]));
      for (final value in ['1.90', '3.45', '3.10', '60.0%']) {
        expect(
          find.descendant(of: table, matching: find.text(value)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: table, matching: find.text('20.0%')),
        findsNWidgets(2),
      );
      expect(find.text('+0.15'), findsNWidgets(2));
      expect(find.text('-0.05'), findsOneWidget);
      expect(find.text('主次均未命中'), findsOneWidget);
      expect(find.text('赢半'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, boundary, 'card-${width.toInt()}');
      await tester.tap(find.text('战绩 / 指数 / 盈亏'));
      await tester.pumpAndSettle();
      expect(repo.detailReads, 1);
      expect(find.text('15'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(
        find.descendant(of: table, matching: find.text('主胜')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('盈亏').last);
      await tester.tap(find.text('盈亏').last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -380));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profit-support-tree')), findsNothing);
      final settlement = find.byKey(const ValueKey('profit-settlement-tree'));
      Finder inTree(Finder tree, String label) =>
          find.descendant(of: tree, matching: find.text(label));
      for (final source in ['竞彩盈亏', '欧赔盈亏', '让球盈亏']) {
        expect(inTree(settlement, source), findsNWidgets(3));
      }
      expect(inTree(settlement, '亚盘热度'), findsNWidgets(2));
      expect(inTree(settlement, '大小球投注盈亏（三球半/四球）'), findsOneWidget);
      // 2.25 / 1.63 → 1 / (1/2.25 + 1/1.63) = 94.5%
      expect(
        find.descendant(
          of: settlement,
          matching: find.byKey(const ValueKey('margin-大小球盈亏')),
        ),
        findsOneWidget,
      );
      expect(inTree(settlement, '大小球 返还率 94.5% · 抽水 5.5%'), findsOneWidget);
      expect(inTree(settlement, '投注热度 34.7%'), findsOneWidget);
      expect(inTree(settlement, '投注热度 65.3%'), findsOneWidget);
      for (final value in [
        '大小球赔率 2.25',
        '大小球赔率 1.63',
        '盈亏率 +21.9%',
        '盈亏率 -6.4%',
      ]) {
        expect(inTree(settlement, value), findsOneWidget);
      }
      expect(inTree(settlement, '+1096.3万'), findsOneWidget);
      expect(inTree(settlement, '−322.0万'), findsOneWidget);
      // Each outcome has two paired charts, both on the same axis.
      for (final label in ['主胜', '平局', '客胜']) {
        final i = ['主胜', '平局', '客胜'].indexOf(label);
        final header = tester.getTopLeft(inTree(settlement, label)).dy;
        final actual = tester.getTopLeft(inTree(settlement, '竞彩盈亏').at(i)).dy;
        final simulated = tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(ValueKey('profit-竞彩盈亏-$i')),
                matching: find.bySemanticsLabel(RegExp(r'^模拟盈亏 ')),
              ),
            )
            .dy;
        final european = tester.getTopLeft(inTree(settlement, '欧赔盈亏').at(i)).dy;
        expect(header, lessThan(actual));
        expect(actual, lessThan(simulated));
        expect(simulated, lessThan(european));
        if (i < 2) {
          expect(
            european,
            lessThan(tester.getTopLeft(inTree(settlement, ['平局', '客胜'][i])).dy),
          );
        }
      }
      final labels = ['竞彩赔率 1.90', '竞彩支持率 55.1%', '盈亏率 -4.7%']
          .map((label) => tester.getTopLeft(inTree(settlement, label).first))
          .toList();
      expect(labels[0].dx, labels[1].dx);
      expect(labels[1].dx, labels[2].dx);
      expect(labels[0].dy, lessThan(labels[1].dy));
      expect(labels[1].dy, lessThan(labels[2].dy));
      expect(inTree(settlement, '竞彩支持率 55.1%'), findsOneWidget);
      expect(inTree(settlement, '模拟支持率 60.0%'), findsNWidgets(2));
      expect(inTree(settlement, '隐含概率 46.2%'), findsOneWidget);
      expect(inTree(settlement, '热度 62.5%'), findsOneWidget);
      expect(inTree(settlement, '支持率 —'), findsNWidgets(3));
      expect(inTree(settlement, '−234.5万'), findsOneWidget);
      expect(inTree(settlement, '−700.0万'), findsOneWidget);
      expect(inTree(settlement, '盈亏率 -14.0%'), findsNothing);
      expect(inTree(settlement, '竞彩赔率 1.90'), findsOneWidget);
      expect(inTree(settlement, '竞彩赔率 3.45'), findsOneWidget);
      expect(inTree(settlement, '竞彩赔率 3.10'), findsOneWidget);
      for (final price in ['2.05', '3.40', '3.25']) {
        expect(inTree(settlement, '威廉赔率 $price'), findsOneWidget);
      }
      final euroHome = find.byKey(const ValueKey('profit-欧赔盈亏-0'));
      expect(inTree(euroHome, '+264.5万'), findsOneWidget);
      expect(inTree(euroHome, '−1150.0万'), findsOneWidget);
      final primaryLabel = tester.getCenter(inTree(euroHome, '+264.5万'));
      final simulatedLabel = tester.getCenter(inTree(euroHome, '−1150.0万'));
      final simulatedShare = tester.getCenter(inTree(euroHome, '模拟支持率 60.0%'));
      expect((simulatedShare.dy - simulatedLabel.dy).abs(), lessThan(10));
      expect(simulatedLabel.dy, greaterThan(primaryLabel.dy));
      expect(simulatedLabel.dx, lessThan(primaryLabel.dx));
      expect(inTree(settlement, '模拟盈亏'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^模拟盈亏 ')), findsNWidgets(6));
      expect(find.bySemanticsLabel('模拟盈亏 −1150.0万'), findsOneWidget);
      expect(inTree(settlement, '−937.5万'), findsOneWidget);
      expect(inTree(settlement, '让球赔率 —'), findsNWidgets(3));
      expect(find.text('收起测算明细'), findsNothing);
      expect(find.text('查看赔率与盈亏率'), findsNothing);
      await Scrollable.ensureVisible(
        tester.element(inTree(settlement, '胜平负')),
        alignment: .12,
      );
      await tester.pumpAndSettle();
      await capture(tester, boundary, 'profit-outcomes-${width.toInt()}');
      expect(tester.takeException(), isNull);

      final trendTab = find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('结论'),
      );
      await tester.ensureVisible(trendTab);
      await tester.pumpAndSettle();
      await tester.tap(trendTab);
      await tester.pumpAndSettle();
      final trendFinal = find.byKey(const ValueKey('trend-final'));
      await tester.scrollUntilVisible(
        trendFinal,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(trendFinal, findsOneWidget);
      expect(find.text('最终投票'), findsOneWidget);
      for (final route in ['战绩 → ', '指数 → ', '盈亏 → ']) {
        expect(find.textContaining(route), findsOneWidget);
      }
      await capture(tester, boundary, 'trend-${width.toInt()}');
      expect(tester.takeException(), isNull);

      final temperTab = find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('性情'),
      );
      await tester.ensureVisible(temperTab);
      await tester.pumpAndSettle();
      await tester.tap(temperTab);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('temperament-total')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('temperament-situation')),
        findsOneWidget,
      );
      expect(find.textContaining('逆反率'), findsOneWidget);
      expect(find.textContaining('一致性'), findsOneWidget);
      expect(find.byKey(const ValueKey('trend-final')), findsNothing);
      await capture(tester, boundary, 'temperament-${width.toInt()}');
      expect(tester.takeException(), isNull);

      final goalsTab = find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('球数'),
      );
      await tester.ensureVisible(goalsTab);
      await tester.pumpAndSettle();
      await tester.tap(goalsTab);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('goals-market')), findsOneWidget);
      expect(find.byKey(const ValueKey('goals-focus')), findsOneWidget);
      // 夹具：倾向小、综合均值 2.62 高于盘 2.5 为大、压力小、均衡小、庄家 2 小、平台 3 大、模型大；邪修夹具没给方向。
      expect(find.textContaining('偏大 3 项'), findsOneWidget);
      expect(find.textContaining('偏小 4 项'), findsOneWidget);
      expect(find.text('邪修主推 —'), findsOneWidget);
      expect(find.byKey(const ValueKey('temperament-total')), findsNothing);
      for (final label in ['历史平均球数', '综合均值', '投注大球比例', '预测本场进球数']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('3.13'), findsOneWidget);
      expect(find.text('34.7%'), findsOneWidget);
      expect(find.text('回归小球警示'), findsOneWidget);
      expect(find.text('追大组：追大2.5 / 4球 / 2:2'), findsOneWidget);
      await capture(tester, boundary, 'goals-${width.toInt()}');
      final evil = find.byKey(const ValueKey('goals-evil'));
      await Scrollable.ensureVisible(tester.element(evil), alignment: .1);
      await tester.pumpAndSettle();
      await capture(tester, boundary, 'goals-evil-${width.toInt()}');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'form strip scroll and expanded history survive tab changes independently',
    (tester) async {
      final row = fixture();
      final results = [
        'win',
        'win',
        'win',
        'win',
        'loss',
        'win',
        'win',
        'draw',
        'win',
        'win',
      ];
      row['home'] = '利物浦';
      row['homeRecent'] = {
        'sample': results.length,
        'draws': 1,
        'matches': [
          for (final result in results) {'result': result, 'league': '战绩明细测试'},
        ],
      };
      await mount(tester, FakeRepository([row]), 320, GlobalKey(), scale: 1.4);
      Future<void> reveal(Finder finder) async {
        await Scrollable.ensureVisible(tester.element(finder), alignment: .4);
        await tester.pumpAndSettle();
      }

      Future<void> tapLabel(String label) async {
        final target = find.text(label);
        await reveal(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapLabel('战绩 / 指数 / 盈亏');
      final section = find.byKey(
        PageStorageKey("${row['matchId']}/利物浦 · 近10场"),
      );
      final strip = find.descendant(
        of: section,
        matching: find.byType(SingleChildScrollView),
      );
      final scroller = find.descendant(
        of: strip,
        matching: find.byType(Scrollable),
      );
      ScrollPosition position() =>
          tester.state<ScrollableState>(scroller).position;
      await tapLabel('利物浦 · 近10场');
      await tapLabel('指数');
      await tapLabel('战绩');
      expect(tester.takeException(), isNull);
      expect(find.text('战绩明细测试'), findsNWidgets(10));
      await reveal(strip);
      await tester.drag(strip, const Offset(-180, 0));
      await tester.pumpAndSettle();
      final offset = position().pixels;
      expect(offset, greaterThan(0));
      await tapLabel('盈亏');
      await tapLabel('战绩');
      expect(tester.takeException(), isNull);
      expect(position().pixels, closeTo(offset, 0.01));
      expect(find.text('战绩明细测试'), findsNWidgets(10));
      await tapLabel('利物浦 · 近10场');
      expect(find.text('战绩明细测试'), findsNothing);
    },
  );

  testWidgets(
    'euro quote uses William then Bet365 per outcome, otherwise blank',
    (tester) async {
      final row = fixture();
      row['companyQuotes'] = [
        {
          'key': 'william',
          'euroOdds': {
            'latest': ['1.91', null, 0],
          },
        },
        {
          'key': 'bet365',
          'euroOdds': {
            'latest': ['2.08', '3.80', ''],
          },
        },
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ObservationDetails(row: row)),
          ),
        ),
      );
      await tester.tap(find.text('盈亏'));
      await tester.pumpAndSettle();
      expect(find.text('威廉赔率 1.91'), findsOneWidget);
      expect(find.text('Bet365赔率 3.80'), findsOneWidget);
      expect(find.text('欧赔 '), findsOneWidget);
      expect(find.text('Bet365赔率 2.08'), findsNothing);
      final euroDraw = find.byKey(const ValueKey('profit-欧赔盈亏-1'));
      expect(
        find.descendant(
          of: euroDraw,
          matching: find.bySemanticsLabel('模拟盈亏 +1200.0万'),
        ),
        findsOneWidget,
      );
      final euroAway = find.byKey(const ValueKey('profit-欧赔盈亏-2'));
      expect(
        find.descendant(of: euroAway, matching: find.text('盈亏率 —')),
        findsOneWidget,
      );
    },
  );

  testWidgets('missing under water only suppresses the under settlement', (
    tester,
  ) async {
    final row = fixture();
    (row['goalsLine'] as Map)['latestOdds'] = ['1.25', null];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ObservationDetails(row: row)),
        ),
      ),
    );
    await tester.tap(find.text('盈亏'));
    await tester.pumpAndSettle();
    expect(find.text('大小球赔率 2.25'), findsOneWidget);
    expect(find.text('大小球赔率 —'), findsOneWidget);
    expect(find.text('盈亏率 +21.9%'), findsOneWidget);
    expect(find.text('盈亏率 -6.4%'), findsNothing);
    expect(find.text('投注热度 65.3%'), findsOneWidget);
  });

  final previewMatch = Platform.environment['YUANBAO_HISTORY_SAMPLE'];
  testWidgets(
    'renders a saved match with the full team form strips',
    (tester) async {
      final row = object(jsonDecode(File(previewMatch!).readAsStringSync()));
      final boundary = GlobalKey();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: yuanbaoTheme().copyWith(
              textTheme: yuanbaoTheme().textTheme.apply(
                fontFamily: 'UiTestChinese',
              ),
            ),
            home: Scaffold(
              appBar: AppBar(title: Text("${row['home']} · ${row['guest']}")),
              body: SingleChildScrollView(child: ObservationDetails(row: row)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final homeMatches = array(object(row['homeRecent'])['matches']);
      final homeSection = find.byKey(
        PageStorageKey("${row['matchId']}/${row['home']} · 近10场"),
      );
      final badges = find.descendant(
        of: homeSection,
        matching: find.byWidgetPredicate(
          (w) => w is Text && ['胜', '平', '负', '—'].contains(w.data),
        ),
      );
      expect(
        badges.evaluate().map((e) => (e.widget as Text).data),
        homeMatches.map((m) => historyResult(object(m), row['home'])),
      );
      expect(tester.takeException(), isNull);
      await capture(tester, boundary, 'history-${row['matchId']}');
      await tester.tap(find.text('盈亏'));
      await tester.pumpAndSettle();
      final tree = find.byKey(const ValueKey('profit-settlement-tree'));
      final section = find.descendant(of: tree, matching: find.text('庄家盈亏'));
      await Scrollable.ensureVisible(tester.element(section), alignment: .12);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await capture(tester, boundary, 'profit-settlement-${row['matchId']}');
      await Scrollable.ensureVisible(tester.element(find.text('大球全赢')));
      await tester.pumpAndSettle();
      await capture(tester, boundary, 'profit-goals-heat-${row['matchId']}');
    },
    skip: previewMatch == null,
  );

  for (final decision in {'rejected': '二次剔除', 'retained': '二次保留'}.entries) {
    testWidgets(
      'collapsed cached card shows ${decision.value} beside the primary pick',
      (tester) async {
        final row = fixture(confirmed: false)
          ..['home'] = '哥伦布机员'
          ..['guest'] = '迈阿密国际';
        row['secondaryDecision'] = {
          'version': 'secondary-v4-h2h-required',
          'threshold': .225,
          'minimumHeadToHead': 1,
          'headToHeadSample': 11,
          'decision': decision.key,
        };
        final repo = FakeRepository([row]);
        await mount(tester, repo, 320, GlobalKey(), scale: 1.3);
        final primary = tester.getRect(find.text('入选平'));
        final badge = tester.getRect(find.text(decision.value));
        expect(badge.center.dx, closeTo(primary.center.dx, 1));
        expect(badge.top - primary.bottom, inInclusiveRange(0, 20));
        expect(repo.detailReads, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('missing data and enlarged text stay usable', (tester) async {
    final boundary = GlobalKey(),
        row = fixture(confirmed: false, home: 0, away: 0);
    row.remove('frontendAnalysis');
    row.remove('history');
    row.remove('companyQuotes');
    final repo = FakeRepository([row]);
    await mount(tester, repo, 320, boundary, scale: 1.3);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(find.text('命中平局'), findsNothing);
    expect(find.text('VS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings shows manual LAN address without losing local cache', (
    tester,
  ) async {
    final repo = FakeRepository([fixture()]);
    await mount(tester, repo, 320, GlobalKey());
    await tester.tap(find.byTooltip('连接后台与缓存信息'));
    await tester.pumpAndSettle();
    expect(find.text('连接你的后台'), findsOneWidget);
    expect(find.text('保存并检查更新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all dates and selected filters operate on cached matches', (
    tester,
  ) async {
    final second = fixture();
    second['matchId'] = 'ui-other';
    second['jingcaiId'] = '';
    second['date'] = day(beijingNow().subtract(const Duration(days: 1)));
    second['nonSportterySignal'] = {'state': 'not_selected'};
    final repo = FakeRepository([fixture(), second]);
    await mount(tester, repo, 320, GlobalKey());
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('今天与全部日期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部缓存日期').last);
    await tester.pumpAndSettle();
    expect(find.text('全部缓存日期'), findsOneWidget);
    await tester.tap(find.byTooltip('入选筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('只看入选平'));
    await tester.pumpAndSettle();
    expect(find.text('入选平').first, findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(repo.detailReads, 0);
  });

  testWidgets(
    'navigation keeps filters and moves data controls out of match cards',
    (tester) async {
      final repo = FakeRepository([fixture()]);
      final boundary = GlobalKey();
      await mount(tester, repo, 390, boundary);
      await tester.tap(find.text('复盘'));
      await tester.pumpAndSettle();
      expect(find.text('次选命中率'), findsOneWidget);
      await capture(tester, boundary, 'review');
      await tester.tap(find.text('数据'));
      await tester.pumpAndSettle();
      expect(find.text(repo.serverUrl), findsOneWidget);
      expect(find.text('检查数据更新'), findsOneWidget);
      await capture(tester, boundary, 'data');
      await tester.tap(find.text('赛程'));
      await tester.pumpAndSettle();
      expect(find.text('比赛列表'), findsOneWidget);
    },
  );

  testWidgets(
    'enhanced badge uses disjoint minima from existing offline details',
    (tester) async {
      final full = fixture();
      final analysis = full['frontendAnalysis'] as Map;
      final official = <double>[-10, 0, 4];
      analysis['weightedFeatureInputs'] = {'officialProfitRates': official};
      analysis['roiSimulation'] = {
        'markets': [
          {
            'key': 'simulation',
            'simulated': true,
            'oddsAvailable': true,
            'bookmakerByOutcome': [
              for (final d in ['home', 'draw', 'away'])
                {
                  'outcome': d,
                  'available': true,
                  'odds': 2,
                  'totalStake': 100,
                  'bookmakerProfit': d == 'away' ? -8 : 1,
                },
            ],
          },
        ],
      };
      final summary = fixture()..['sportteryCard'] = {};
      (summary['frontendAnalysis'] as Map).remove('roiSimulation');
      final repo = FakeRepository([summary])..fullRecord = full;
      await mount(tester, repo, 320, GlobalKey(), scale: 1.3);
      expect(find.text('二次增强'), findsOneWidget);
      expect(repo.detailReads, 1);
      expect(tester.takeException(), isNull);
      official[2] =
          -10; // Tied official minimum overlaps the simulated away minimum.
      expect(ObservationView(full).secondaryEnhanced, isFalse);
      official[2] = 4;
      (full['secondaryDecision'] as Map)['decision'] = 'rejected';
      expect(ObservationView(full).secondaryEnhanced, isFalse);
    },
  );

  testWidgets('older summary reads missing markets from local details', (
    tester,
  ) async {
    final summary = fixture();
    (summary['frontendAnalysis'] as Map).remove('roiSimulation');
    final repo = FakeRepository([summary])..fullRecord = fixture();
    await mount(tester, repo, 390, GlobalKey());
    final table = find.ancestor(
      of: find.text('威廉−体彩'),
      matching: find.byType(Table),
    );
    expect(
      find.descendant(of: table, matching: find.text('60.0%')),
      findsOneWidget,
    );
    expect(repo.detailReads, 1);
  });

  testWidgets('detail failure can retry locally without another sync', (
    tester,
  ) async {
    final repo = FakeRepository([fixture()])..failDetails = true;
    await mount(tester, repo, 320, GlobalKey());
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -550));
    await tester.pumpAndSettle();
    await tester.tap(find.text('战绩 / 指数 / 盈亏'));
    await tester.pumpAndSettle();
    expect(find.text('重新读取'), findsOneWidget);
    repo.failDetails = false;
    await tester.ensureVisible(find.text('重新读取'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('联赛排名与赛程'), findsOneWidget);
    expect(repo.detailReads, 2);
    expect(tester.takeException(), isNull);
  });

  test(
    'prediction follows selected metadata and confirmed regulation score',
    () {
      final pending = ObservationView(
        fixture(confirmed: false, home: 0, away: 0),
      );
      expect(pending.primaryLabel, '入选平 · 待赛果');
      expect(pending.totalsOutcome, '待赛果核对');
      expect(pending.alternative, 'home');
      final zero = ObservationView(fixture(home: 0, away: 0));
      expect(zero.draw, true);
      expect(zero.primaryLabel, '命中平局');
      expect(zero.alternativeOutcome, '主选平命中');
      final stale = fixture();
      object(stale['frozenDrawSignal']);
      (stale['frozenDrawSignal'] as Map).remove('selectionVersion');
      expect(ObservationView(stale).selected, false);
      expect(ObservationView(stale).alternative, null);
    },
  );

  test('quarter lines split correctly; missing prices are not zero', () {
    for (final entry in {
      2.0: '全赢',
      2.25: '全赢',
      2.5: '全赢',
      2.75: '赢半',
      3.0: '走盘',
      3.25: '输半',
      3.5: '全输',
    }.entries) {
      final row = fixture();
      (row['totalsPrediction'] as Map)['line'] = entry.key;
      expect(ObservationView(row).totalsOutcome, entry.value);
    }
    final row = fixture();
    row['companyQuotes'] = [];
    expect(ObservationView(row).differences, [null, null, null]);
    (row['frontendAnalysis'] as Map)['averageEuroOdds'] = [2.0, 3.4, 2.0];
    expect(ObservationView(row).alternative, null);
  });
}
