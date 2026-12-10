import 'package:flutter/material.dart';
import 'dart:typed_data';
import '../data/offline_repository.dart';
import '../models/observation_view.dart';
import '../models/trend_vote.dart' show outcomeLabels;
import 'observation_details.dart';

const _ink = Color(0xFF142B4B);
const _blue = Color(0xFF2762E9);
const _muted = Color(0xFF697B92);
const _green = Color(0xFF168263);
const _red = Color(0xFFC64250);

class ObservationCard extends StatefulWidget {
  const ObservationCard({
    super.key,
    required this.row,
    required this.repository,
    this.showDate = false,
    this.loadDetails,
  });
  final Json row;
  final ObservationRepository repository;
  final bool showDate;
  final Future<Json?> Function()? loadDetails;
  @override
  State<ObservationCard> createState() => _ObservationCardState();
}

class _ObservationCardState extends State<ObservationCard> {
  bool _expanded = false;
  bool _loading = false;
  Json? _details;
  String? _error;
  int _loadSequence = 0;

  late SportteryCardValues _markets;
  bool _enhanced = false;
  Json? _trend;

  @override
  void initState() {
    super.initState();
    _readMarkets();
  }

  void _readMarkets() {
    final row = widget.row;
    _markets = sportteryCardValues(row);
    final view = ObservationView(row);
    _enhanced = view.secondaryEnhanced;
    _readTrend(row);
    // Old compact records have neither the card fields nor the full market list.
    // Look up only a visible lottery fixture, from its existing offline payload.
    if ((row['sportteryCard'] == null ||
            (row['secondaryEnhanced'] == null &&
                view.secondaryLabel == '二次保留')) &&
        view.sporttery &&
        !object(row['frontendAnalysis']).containsKey('roiSimulation') &&
        widget.loadDetails != null) {
      _readLegacyMarkets(row);
    }
  }

  /// 三路投票结果（离线缓存的 trend 字段）。
  void _readTrend(Json row) {
    final saved = row['trend'];
    if (saved is Map) {
      _trend = Map<String, dynamic>.from(saved);
      return;
    }
    // 旧缓存没有 trend：由仓库在后台从本地明细补齐，卡片不读完整明细。
    _trend = null;
  }

  Widget _badge(String label, Color color, Color background) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    ),
  );

  Widget? _trendBadge(ObservationView view) {
    final trend = _trend;
    if (trend == null) return null;
    final outcomes = [
      for (final o in array(trend['outcomes']))
        if (o is int && o >= 0 && o < 3) o,
    ];
    final note = text(trend['note'], '');
    if (outcomes.isEmpty) {
      final label = note.contains('放弃')
          ? '投票放弃'
          : note.contains('剔除')
          ? '投票剔除'
          : null;
      return label == null
          ? null
          : _badge(label, _muted, const Color(0xFFF1F4F8));
    }
    final picks = outcomes.length == 1
        ? outcomeLabels[outcomes.single]
        : outcomes.map((o) => '主平客'[o]).join('/');
    if (!view.confirmed) {
      return _badge(
        '投票 $picks',
        const Color(0xFFB67712),
        const Color(0xFFFFF4E5),
      );
    }
    final h = number(widget.row['homeScore'])!,
        a = number(widget.row['awayScore'])!;
    final actual = h > a
        ? 0
        : h == a
        ? 1
        : 2;
    final hit = outcomes.contains(actual);
    return _badge(
      '投票 $picks · ${hit ? '命中' : '未中'}',
      hit ? _green : _red,
      hit ? const Color(0xFFE6F5EF) : const Color(0xFFFFECEC),
    );
  }

  Future<void> _readLegacyMarkets(Json row) async {
    try {
      final full = await widget.loadDetails!();
      if (full != null && mounted && identical(widget.row, row)) {
        setState(() {
          _markets = sportteryCardValues(full);
          _enhanced = ObservationView(full).secondaryEnhanced;
        });
      }
    } catch (_) {
      // Keep any saved company quotes visible when the stored details cannot be read.
    }
  }

  @override
  void didUpdateWidget(covariant ObservationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.row, widget.row)) {
      _readMarkets();
      _loadSequence++;
      _expanded = false;
      _loading = false;
      _details = null;
      _error = null;
    }
  }

  Future<void> _loadDetails() async {
    final sequence = ++_loadSequence;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final details = widget.loadDetails == null
          ? widget.row
          : await widget.loadDetails!();
      if (details == null) throw StateError('本场缓存明细缺失，请重新同步');
      if (mounted && sequence == _loadSequence) {
        setState(() {
          _details = details;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted && sequence == _loadSequence) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      if (!_expanded) {
        _loadSequence++;
        _details = null;
        _loading = false;
        _error = null;
      }
    });
    if (_expanded) _loadDetails();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row, view = ObservationView(widget.row);
    final probs = view.probabilities;
    final secondary = _enhanced ? '二次增强' : view.secondaryLabel;
    final showSecondaryBadge =
        view.selected &&
        (_enhanced || secondary == '二次剔除' || secondary == '二次保留');
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: view.selected
              ? const Color(0xFFB6CBFF)
              : const Color(0xFFE4E9F1),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x050A2348),
            offset: Offset(0, 3),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFFe8f1ed),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 5,
                    children: [
                      Text(
                        text(row['league']),
                        style: const TextStyle(
                          fontSize: 14,
                          color: _ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (view.sporttery)
                        Text(
                          text(row['jingcaiId']),
                          style: const TextStyle(
                            fontSize: 13,
                            color: _blue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (view.singleLabel.isNotEmpty)
                        Container(
                          key: const ValueKey('single-badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFECEC),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            view.singleLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              color: _red,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      Text(
                        '${widget.showDate ? '${text(row['date'])} ' : ''}${kickoff(row['matchTime'])}',
                        style: const TextStyle(fontSize: 13, color: _muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  view.confirmed ? '完赛' : text(row['displayState'], '待赛果'),
                  style: const TextStyle(fontSize: 13, color: _muted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _team(
                    text(row['home']),
                    view.standingText(true),
                    true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        view.confirmed
                            ? '${row['homeScore']} : ${row['awayScore']}'
                            : 'VS',
                        style: TextStyle(
                          fontSize: view.confirmed ? 28 : 24,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      if (view.selected)
                        _badge('入选平', _blue, const Color(0xFFEDF3FF)),
                      if (view.trimmedByTightening)
                        _badge('收缩未入选', _muted, const Color(0xFFF1F4F8)),
                      if (showSecondaryBadge)
                        _badge(
                          secondary,
                          secondary == '二次剔除'
                              ? _red
                              : _enhanced
                              ? const Color(0xFF6838A7)
                              : _green,
                          secondary == '二次剔除'
                              ? const Color(0xFFFFECEC)
                              : _enhanced
                              ? const Color(0xFFF0EAFE)
                              : const Color(0xFFE6F5EF),
                        ),
                      ?_trendBadge(view),
                    ],
                  ),
                ),
                Expanded(
                  child: _team(
                    text(row['guest']),
                    view.standingText(false),
                    false,
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF5F8FF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _decision(
                      view.sporttery ? '模型 · 平局' : '非竞彩 · 平局',
                      view.primaryLabel,
                      view.selected
                          ? (view.draw
                                ? _green
                                : view.confirmed
                                ? const Color(0xFFB67712)
                                : _blue)
                          : _muted,
                      '',
                    ),
                  ),
                  const VerticalDivider(width: 1, color: Color(0xFFE1E8F6)),
                  Expanded(
                    child: _decision(
                      '胜负次选',
                      view.alternativeLabel,
                      _blue,
                      view.alternativeOutcome,
                    ),
                  ),
                  const VerticalDivider(width: 1, color: Color(0xFFE1E8F6)),
                  Expanded(
                    child: _decision(
                      '大小球',
                      view.totalsLabel,
                      _ink,
                      view.totalsOutcome,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.scoreboard_outlined, size: 17, color: _muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    view.scoreLabel,
                    style: const TextStyle(
                      fontSize: 14,
                      color: _muted,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: List.generate(
                3,
                (i) => Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == 2 ? 0 : 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Text(
                              ['主胜', '平局', '客胜'][i],
                              style: const TextStyle(
                                fontSize: 13,
                                color: _muted,
                              ),
                            ),
                            Text(
                              percent(probs[i]),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _ink,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (probs[i] ?? 0) / 100,
                            color: [
                              const Color(0xFF19AE8C),
                              const Color(0xFFE8A935),
                              const Color(0xFF4F8DF2),
                            ][i],
                            backgroundColor: const Color(0xFFE8EDF5),
                            minHeight: 4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Wrap(
              spacing: 15,
              runSpacing: 5,
              children: [
                Text(
                  '近10场平局  ${view.ratio('homeRecent')} / ${view.ratio('awayRecent')}',
                  style: const TextStyle(fontSize: 13, color: _muted),
                ),
                Text(
                  '交锋平局  ${view.ratio('headToHead')}',
                  style: const TextStyle(fontSize: 13, color: _muted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: _oddsTable(view),
          ),
          Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFEDF0F6))),
            ),
            padding: const EdgeInsets.only(left: 14, right: 4),
            child: Row(
              children: [
                if (showSecondaryBadge)
                  const Spacer()
                else
                  Expanded(
                    child: Text(
                      secondary,
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                  ),
                TextButton(
                  onPressed: _toggle,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _expanded ? '收起详情' : '战绩 / 指数 / 盈亏',
                        style: const TextStyle(fontSize: 14),
                      ),
                      Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_expanded && _loading)
            const Padding(
              padding: EdgeInsets.all(22),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_expanded && _error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    '本地明细读取失败：$_error',
                    style: const TextStyle(fontSize: 14, color: _red),
                  ),
                  TextButton(
                    onPressed: _loadDetails,
                    child: const Text('重新读取'),
                  ),
                ],
              ),
            ),
          if (_expanded && _details != null) ObservationDetails(row: _details!),
        ],
      ),
    );
  }

  Widget _oddsTable(ObservationView view) {
    final differences = view.differences;
    Widget cell(String value, Color color, {bool title = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text(
        value,
        textAlign: title ? TextAlign.left : TextAlign.right,
        style: TextStyle(
          fontSize: title ? 13 : 15,
          color: color,
          fontWeight: title ? FontWeight.w600 : FontWeight.w700,
        ),
      ),
    );
    TableRow values(String label, List<String> values, List<Color> colors) =>
        TableRow(
          children: [
            cell(label, _muted, title: true),
            for (var i = 0; i < 3; i++)
              cell(values[i], values[i] == '—' ? _muted : colors[i]),
          ],
        );
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: const {0: IntrinsicColumnWidth()},
      children: [
        TableRow(
          children: [
            const SizedBox.shrink(),
            for (final direction in ['主胜', '平局', '客胜'])
              Text(
                direction,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 13, color: _muted),
              ),
          ],
        ),
        values(
          '威廉−体彩',
          [
            for (final d in differences)
              d == null ? '—' : '${d > 0 ? '+' : ''}${decimal(d)}',
          ],
          [
            for (final d in differences)
              d == null || d == 0
                  ? _muted
                  : d > 0
                  ? _red
                  : _green,
          ],
        ),
        values(
          '竞彩赔率',
          [for (final price in _markets.odds) decimal(price)],
          const [Color(0xFF704397), Color(0xFF704397), Color(0xFF704397)],
        ),
        values(
          '模拟支持率',
          [for (final share in _markets.simulatedShares) percent(share)],
          const [_blue, _blue, _blue],
        ),
      ],
    );
  }

  Widget _team(String name, String standing, bool home) => Column(
    children: [
      Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(9),
            bottom: Radius.circular(17),
          ),
          color: home ? const Color(0xFFEEF3FF) : const Color(0xFFFFF6E5),
          border: Border.all(
            color: home ? const Color(0xFFDCE6FE) : const Color(0xFFFFEAC1),
          ),
        ),
        child: _TeamBadge(
          key: ValueKey((
            widget.repository.serverUrl,
            widget.row[home ? 'homeLogo' : 'guestLogo'],
            widget.repository.lastSync,
          )),
          repository: widget.repository,
          source: text(widget.row[home ? 'homeLogo' : 'guestLogo'], ''),
          name: name,
          home: home,
        ),
      ),
      const SizedBox(height: 8),
      // 名称固定两行高度，主客两侧等高，队徽与比分保持在同一水平线。
      Builder(
        builder: (context) => SizedBox(
          height: MediaQuery.textScalerOf(context).scale(17 * 1.3 * 2),
          child: Center(
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: _ink,
                height: 1.3,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          standing,
          maxLines: 1,
          style: const TextStyle(fontSize: 12, color: _muted),
        ),
      ),
    ],
  );

  Widget _decision(String title, String value, Color color, String outcome) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 13, color: _muted)),
            const SizedBox(height: 7),
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: color,
                height: 1.35,
              ),
            ),
            if (outcome.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  outcome,
                  style: const TextStyle(
                    fontSize: 12,
                    color: _muted,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        ),
      );
}

class _TeamBadge extends StatefulWidget {
  const _TeamBadge({
    super.key,
    required this.repository,
    required this.source,
    required this.name,
    required this.home,
  });
  final ObservationRepository repository;
  final String source, name;
  final bool home;
  @override
  State<_TeamBadge> createState() => _TeamBadgeState();
}

class _TeamBadgeState extends State<_TeamBadge> {
  late final Future<Uint8List?>? image = widget.source.isEmpty
      ? null
      : widget.repository.teamLogo(widget.source);

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      widget.name.characters.take(2).toString(),
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: widget.home ? _blue : const Color(0xFFB67E17),
      ),
    );
    if (image == null) return fallback;
    return FutureBuilder<Uint8List?>(
      future: image,
      builder: (_, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return fallback;
        return Image.memory(
          bytes,
          width: 38,
          height: 38,
          fit: BoxFit.contain,
          cacheWidth: 128,
          semanticLabel: '${widget.name}队徽',
          frameBuilder: (_, child, frame, _) =>
              frame == null ? fallback : child,
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
  }
}
