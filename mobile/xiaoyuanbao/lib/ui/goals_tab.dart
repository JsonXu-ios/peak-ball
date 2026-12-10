part of 'observation_details.dart';

// 「球数」页：指标清单里跟球数有关的展示项（B14、F02–F04、G、K09–K15、M01–M18）。
// 数值全部来自同步数据里的 goalIndicators，这里只排版；
// 「重点」只是把各项指标已有的大小球方向数一遍，不产生新的预测。
// 颜色沿用分析页：绿色 = 大球，红色 = 小球，蓝色 = 提醒。

const _goalOver = Color(0xFF178A55);
const _goalUnder = Color(0xFFB63646);
const _goalHint = Color(0xFF2F6FDE);

Color? _toneColor(dynamic tone) => switch (tone) {
  'green' => _goalOver,
  'red' => _goalUnder,
  'blue' => _goalHint,
  _ => null,
};

/// 'over' / 'under' / null → 颜色。
Color? _sideColor(String? side) => side == 'over'
    ? _goalOver
    : side == 'under'
    ? _goalUnder
    : null;

typedef _Cell = (String, Color?);

String _goalNumber(dynamic value, [int digits = 2]) {
  final v = number(value);
  if (v == null) return '—';
  final s = v.toStringAsFixed(digits);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

const _balanceLabels = {
  'under': '偏小球',
  'underHidden': '盘口隐藏小球',
  'over': '偏大球',
  'overCorrected': '盘口修正后偏大球',
};

extension _GoalsTab on _ObservationDetailsState {
  /// 带颜色的表格：单元格可以是字符串，也可以是 (文字, 颜色)。
  Widget _goalTable(List<List<Object>> rows) => Table(
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    columnWidths: const {0: FlexColumnWidth(1.15)},
    children: [
      for (final (index, cells) in rows.indexed)
        TableRow(
          decoration: BoxDecoration(
            color: index == 0 ? const Color(0xFFF3F6FB) : Colors.white,
            border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F6))),
          ),
          children: [
            for (final (column, cell) in cells.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 3,
                  vertical: 10,
                ),
                child: Text(
                  cell is _Cell ? cell.$1 : cell as String,
                  textAlign: column == 0 ? TextAlign.left : TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color:
                        (cell is _Cell ? cell.$2 : null) ??
                        (column == 0 || index == 0 ? _muted : _ink),
                    fontWeight: cell is _Cell && cell.$2 != null
                        ? FontWeight.w800
                        : column > 0 && index > 0
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
          ],
        ),
    ],
  );

  Widget _goalTag(String label, String? side) {
    final color = _sideColor(side) ?? _muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: .35)),
      ),
      child: Text(
        '$label ${side == 'over'
            ? '大'
            : side == 'under'
            ? '小'
            : '—'}',
        style: TextStyle(
          fontSize: 13,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  List<Widget> _goals() {
    final row = widget.row;
    final g = object(row['goalIndicators']);
    if (g.isEmpty) {
      return [_note('这场还没有球数指标。同步最新数据后会显示。')];
    }
    final analysis = object(row['frontendAnalysis']);
    final line = object(row['goalsLine']);
    final pressure = array(g['pressure']);
    final recent = array(analysis['qiushutouzhu']);
    final totals = array(g['teamTotals']);
    final averages = array(g['teamAverages']);
    final bands = object(g['bands']);
    final evil = object(g['evil']);
    final pick = object(evil['prediction']);
    final scores = object(evil['scores']);
    final book = object(g['bookmaker']), platform = object(g['platform']);
    final home = text(row['home']), guest = text(row['guest']);
    dynamic at(List<dynamic> list, int i) => i < list.length ? list[i] : null;
    String pair(String key, bool isHome) =>
        _goalNumber(object(bands[key])[isHome ? 'home' : 'guest']);
    final over = number(at(pressure, 0)), under = number(at(pressure, 1));
    final direction = over == null || under == null
        ? '—'
        : over > under
        ? '大球'
        : under > over
        ? '小球'
        : '均衡';
    final view = ObservationView(row);
    final settled = view.confirmed
        ? '${(number(row['homeScore'])! + number(row['awayScore'])!).toInt()} 球'
        : '待赛果';
    final alerts = array(g['balanceRows']).map(object).toList();
    final steps = array(scores['steps']).map(object).toList();
    final inputs = array(evil['inputs']).map(object).toList();
    final zero = text(g['zeroGoalAdvice'], '');
    // 各项指标自己的大小球方向。
    final marketLine = number(analysis['qiushupankou2']);
    String? versus(dynamic value) {
      final v = number(value);
      if (v == null || marketLine == null || marketLine <= 0) return null;
      return v > marketLine
          ? 'over'
          : v < marketLine
          ? 'under'
          : null;
    }

    String? word(String value) => value.contains('大')
        ? 'over'
        : value.contains('小')
        ? 'under'
        : null;
    final pressureSide = direction == '大球'
        ? 'over'
        : direction == '小球'
        ? 'under'
        : null;
    final balanceSide = switch (g['balanceSignal']) {
      'under' || 'underHidden' => 'under',
      'over' || 'overCorrected' => 'over',
      _ => null,
    };
    final evilSide = ['over', 'under'].contains(pick['goalDirection'])
        ? pick['goalDirection'] as String
        : null;
    final sides = <(String, String?)>[
      ('倾向', word(text(g['tendency'], ''))),
      ('综合均值', versus(g['combinedAverage'])),
      ('压力', pressureSide),
      ('均衡', balanceSide),
      ('庄家', versus(object(book['goal'])['total'])),
      ('平台', versus(object(platform['goal'])['total'])),
      ('邪修主推', evilSide),
      ('模型', word(view.totalsLabel)),
    ];
    final overCount = sides.where((s) => s.$2 == 'over').length;
    final underCount = sides.where((s) => s.$2 == 'under').length;
    final lean = overCount > underCount
        ? 'over'
        : underCount > overCount
        ? 'under'
        : null;
    final redAlerts = alerts
        .where(
          (a) =>
              a['tone'] == 'red' || a['tone'] == 'green' || a['tone'] == 'blue',
        )
        .toList();
    return [
      Container(
        key: const ValueKey('goals-focus'),
        child: _block('重点', [
          Text.rich(
            TextSpan(
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              children: [
                TextSpan(
                  text: '偏大 $overCount 项',
                  style: TextStyle(color: lean == 'under' ? _muted : _goalOver),
                ),
                const TextSpan(
                  text: '   :   ',
                  style: TextStyle(color: _muted),
                ),
                TextSpan(
                  text: '偏小 $underCount 项',
                  style: TextStyle(color: lean == 'over' ? _muted : _goalUnder),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          _note(
            '即时盘 ${text(line['latest'])}'
            '${view.confirmed ? '，实际 $settled' : ''}。'
            '绿色 = 大球，红色 = 小球。',
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final s in sides) _goalTag(s.$1, s.$2)],
          ),
          for (final alert in redAlerts) ...[
            const SizedBox(height: 10),
            Text(
              '${text(alert['label'])}：${text(alert['value'])}',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                fontWeight: FontWeight.w600,
                color: _toneColor(alert['tone']),
              ),
            ),
          ],
          const SizedBox(height: 10),
          _note('只是把下面各项指标的方向数了一遍。历史检验里它们的大小球命中率都在 46%–52% 之间，只作参考。'),
        ]),
      ),
      Container(
        key: const ValueKey('goals-market'),
        child: _block('期望与市场', [
          _goalTable([
            ['项目', '数值'],
            for (final item in [
              ('历史平均球数', g['historyAverage']),
              ('近期平均球数', g['recentAverage']),
              ('综合均值', g['combinedAverage']),
            ])
              [item.$1, (_goalNumber(item.$2), _sideColor(versus(item.$2)))],
            ['大小球初盘', text(line['opening'])],
            ['大小球即时盘', text(line['latest'])],
            [
              '大小球倾向',
              (text(g['tendency']), _sideColor(word(text(g['tendency'], '')))),
            ],
            ['模型大小球', (view.totalsLabel, _sideColor(word(view.totalsLabel)))],
            ['实际总进球', settled],
          ]),
          const SizedBox(height: 10),
          _note('均值高于即时盘标绿，低于即时盘标红。'),
        ]),
      ),
      _block('压力与攻防', [
        _goalTable([
          ['项目', '数值'],
          [
            '投注大球比例',
            (
              over == null ? '—' : '${_goalNumber(over, 1)}%',
              pressureSide == 'over' ? _goalOver : null,
            ),
          ],
          [
            '投注小球比例',
            (
              under == null ? '—' : '${_goalNumber(under, 1)}%',
              pressureSide == 'under' ? _goalUnder : null,
            ),
          ],
          ['最近 5 场平均进球数', _goalNumber(at(recent, 2))],
          ['最近 5 场平均丢球数', _goalNumber(at(recent, 3))],
          ['压力方向', (direction, _sideColor(pressureSide))],
        ]),
        const SizedBox(height: 10),
        _note('大、小球比例是按近期均球和即时盘算出的模型压力，不是真实投注比例。'),
      ]),
      Container(
        key: const ValueKey('goals-teams'),
        child: _block('双方球数统计', [
          _table([
            ['项目', home, guest],
            ['总进球数', _goalNumber(at(totals, 0)), _goalNumber(at(totals, 2))],
            ['最大进球数', _goalNumber(at(totals, 1)), _goalNumber(at(totals, 3))],
            ['丢球数', _goalNumber(at(totals, 4)), _goalNumber(at(totals, 5))],
            [
              '场均进球',
              _goalNumber(at(averages, 0)),
              _goalNumber(at(averages, 1)),
            ],
            [
              '场均丢球',
              _goalNumber(at(averages, 2)),
              _goalNumber(at(averages, 3)),
            ],
            ['上档预测（小于盘口）', pair('under', true), pair('under', false)],
            ['预测本场进球数', pair('main', true), pair('main', false)],
            ['下档预测（盘口+2球）', pair('over', true), pair('over', false)],
          ]),
          const SizedBox(height: 10),
          _note('总进球、最大进球、丢球取各队近期最多 5 场的累计。'),
          if (zero.isNotEmpty) _note(zero),
        ]),
      ),
      _block('均衡警示', [
        _goalTable([
          ['项目', '内容'],
          [
            '均衡判断',
            (
              _balanceLabels[g['balanceSignal']] ?? '无明确方向',
              _sideColor(balanceSide),
            ),
          ],
          for (final alert in alerts)
            [
              text(alert['label']),
              (text(alert['value']), _toneColor(alert['tone'])),
            ],
        ]),
        if (alerts.isEmpty) ...[
          const SizedBox(height: 10),
          _note('这场没有触发按条件生成的警示。'),
        ],
      ]),
      _block('庄家 / 平台预测', [
        _goalTable([
          ['项目', '庄家', '平台'],
          [
            '进球数',
            for (final side in [book, platform])
              (
                text(object(side['goal'])['label']),
                _toneColor(object(side['goal'])['tone']),
              ),
          ],
          ['比分', text(book['score']), text(platform['score'])],
          [
            '次选比分',
            text(book['secondaryScore']),
            text(platform['secondaryScore']),
          ],
        ]),
      ]),
      Container(
        key: const ValueKey('goals-evil'),
        child: _block('邪修：小球组 / 追大组', [
          _goalTable([
            ['项目', ('小球组', _goalUnder), ('追大组', _goalOver)],
            for (final item in [
              ('大小球', 'underGoal', 'overGoal'),
              ('球数', 'underTotalText', 'overTotalText'),
              ('比分', 'underScore', 'overScore'),
            ])
              [
                item.$1,
                (text(pick[item.$2]), evilSide == 'under' ? _goalUnder : null),
                (text(pick[item.$3]), evilSide == 'over' ? _goalOver : null),
              ],
          ]),
          const SizedBox(height: 10),
          _goalTable([
            ['项目', '内容'],
            ['一推', text(pick['firstPick'])],
            ['最终主推', (text(pick['mainPick']), _sideColor(evilSide))],
            ['反向', text(pick['reversePick'])],
            [
              '评分',
              '追大 ${_goalNumber(scores['over'])} / 先小 ${_goalNumber(scores['under'])}',
            ],
          ]),
          if (text(pick['mainReason'], '').isNotEmpty) ...[
            const SizedBox(height: 10),
            _note(text(pick['mainReason'])),
          ],
          if (steps.isNotEmpty || inputs.isNotEmpty)
            ExpansionTile(
              key: PageStorageKey('${row["matchId"]}/goals-logic'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: const Text(
                '查看主推逻辑',
                style: TextStyle(
                  fontSize: 14,
                  color: _ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              children: [
                if (inputs.isNotEmpty)
                  _table([
                    ['输入项', '当前值'],
                    for (final input in inputs)
                      [text(input['label']), text(input['value'])],
                  ]),
                if (steps.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _table([
                    ['步骤', '追大', '先小'],
                    for (final step in steps)
                      [
                        text(step['label']),
                        _goalNumber(step['overScore']),
                        _goalNumber(step['underScore']),
                      ],
                  ]),
                  const SizedBox(height: 10),
                  for (final step in steps)
                    if (text(step['detail'], '').isNotEmpty)
                      _note('${text(step['label'])}：${text(step['detail'])}'),
                ],
              ],
            ),
        ]),
      ),
    ];
  }
}
