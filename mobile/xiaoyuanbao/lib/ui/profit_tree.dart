part of 'observation_details.dart';

typedef _PriceQuote = ({String label, double? value});

typedef _MarketRow = ({
  String source,
  String shareLabel,
  List<_PriceQuote> quotes,
  ProfitBook book,
  ProfitBook? comparison,
});
typedef _MarketGroup = ({
  String name,
  List<String> labels,
  List<_MarketRow> rows,
});

const _lossColor = Color(0xFF087553);
const _gainColor = Color(0xFFB63646);
const _axisColor = Color(0xFFCBD5E0);

class _ProfitTree extends StatelessWidget {
  const _ProfitTree({required this.groups});
  final List<_MarketGroup> groups;

  @override
  Widget build(BuildContext context) {
    final limit = groups
        .expand((group) => group.rows)
        .expand((row) => [...row.book.profits, ...?row.comparison?.profits])
        .whereType<double>()
        .fold<double>(0, (max, value) => value.abs() > max ? value.abs() : max);
    return Container(
      key: const ValueKey('profit-settlement-tree'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDCE5ED)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context);
          final sourceWidth = scale.scale(138);
          // When the chart would be too narrow, let it occupy its own line.
          final stacked = constraints.maxWidth - sourceWidth < scale.scale(105);
          final inset = stacked ? 0.0 : sourceWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(
                    '庄家盈亏',
                    style: TextStyle(
                      fontSize: 18,
                      color: _ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text(
                        '← 亏损',
                        style: TextStyle(
                          color: _lossColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '盈利 →',
                        style: TextStyle(
                          color: _gainColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Text(
                '测算本金 ${amount(profitStake).replaceFirst('+', '')}',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
              for (final group in groups) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                        ),
                      ),
                      for (final row in group.rows)
                        if (row.book.payoutRate case final payout?)
                          Text(
                            '${_bookName(row)} 返还率 ${percent(payout)} · '
                            '抽水 ${percent(100 - payout)}',
                            key: ValueKey('margin-${row.source}'),
                            style: const TextStyle(color: _muted, fontSize: 12),
                          ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(left: inset, bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _tick(limit > 0 ? amount(-limit) : ''),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _tick('0'),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _tick(limit > 0 ? amount(limit) : ''),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (var i = 0; i < group.labels.length; i++) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    color: const Color(0xFFEDF2F7),
                    child: Text(
                      group.labels[i],
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                  ),
                  for (final row in group.rows)
                    _profitRow(row, i, limit, inset),
                ],
              ],
            ],
          );
        },
      ),
    );
  }

  /// 抽水行的名称：同一家赔率取其名（竞彩/威廉/亚盘…），混用多家时写「欧赔」。
  String _bookName(_MarketRow row) {
    final names = {
      for (final quote in row.quotes)
        if (quote.value != null) quote.label.replaceAll('赔率', ''),
    };
    return names.length == 1 ? names.first : '欧赔';
  }

  Widget _tick(String value) => Text(
    value,
    style: const TextStyle(
      fontSize: 11,
      color: _muted,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _profitRow(_MarketRow row, int index, double limit, double inset) {
    final comparison = row.comparison;
    final quote = row.quotes[index];
    final profit = row.book.profits[index];
    Color profitColor(double? value) => value == null || value == 0
        ? _muted
        : value < 0
        ? _lossColor
        : _gainColor;
    final color = profitColor(profit);
    final simulatedProfit = comparison?.profits[index];

    Widget bar(double? value) => SizedBox(
      height: 9,
      child: CustomPaint(
        painter: _ProfitBar(
          limit > 0 ? (value ?? 0) / limit : 0,
          profitColor(value),
        ),
      ),
    );
    Widget labelAtAxis(double? value) {
      final label = Text(
        amount(value),
        style: TextStyle(
          color: profitColor(value),
          fontWeight: FontWeight.w800,
          fontSize: 19,
          backgroundColor: Colors.white,
        ),
      );
      if (value == null || value == 0) return Center(child: label);

      final negative = value.isNegative;
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(164)) {
            return Align(
              alignment: negative
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              child: label,
            );
          }
          return Row(
            children: [
              if (!negative) const Spacer(),
              Expanded(
                child: Padding(
                  padding: negative
                      ? const EdgeInsets.only(right: 3)
                      : const EdgeInsets.only(left: 3),
                  child: Align(
                    alignment: negative
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: FittedBox(fit: BoxFit.scaleDown, child: label),
                  ),
                ),
              ),
              if (negative) const Spacer(),
            ],
          );
        },
      );
    }

    Widget chart(double? value, {String? title}) => CustomPaint(
      painter: const _ZeroAxis(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Center(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _ink,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
          labelAtAxis(value),
          bar(value),
        ],
      ),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (comparison == null)
          Text(
            row.source,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
        _metric(
          row.shareLabel,
          percent(row.book.shares[index]),
          const Color(0xFF1D5FA5),
        ),
        if (comparison == null) _quoteMetric(quote),
        _metric('盈亏率', percent(row.book.rates[index], signed: true), color),
      ],
    );
    Widget aligned(Widget metrics, Widget plot) => inset == 0
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [metrics, plot],
          )
        : Row(
            children: [
              SizedBox(width: inset, child: metrics),
              Expanded(child: plot),
            ],
          );
    return Semantics(
      key: ValueKey('profit-${row.source}-$index'),
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFE2E8EF))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (comparison != null) ...[
              _quoteMetric(quote),
              const SizedBox(height: 4),
            ],
            aligned(
              details,
              chart(profit, title: comparison == null ? null : row.source),
            ),
            if (comparison != null) ...[
              const SizedBox(height: 4),
              aligned(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _metric(
                      '模拟支持率',
                      percent(comparison.shares[index]),
                      const Color(0xFF1D5FA5),
                    ),
                    _metric(
                      '模拟盈亏率',
                      percent(comparison.rates[index], signed: true),
                      profitColor(simulatedProfit),
                    ),
                  ],
                ),
                simulatedProfit == null
                    ? chart(null)
                    : Semantics(
                        container: true,
                        label: '模拟盈亏 ${amount(simulatedProfit)}',
                        excludeSemantics: true,
                        child: chart(simulatedProfit),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _quoteMetric(_PriceQuote quote) => _metric(
    quote.label,
    quote.value == null
        ? (quote.label == '欧赔' ? '' : '—')
        : decimal(quote.value),
    const Color(0xFF704397),
  );

  Widget _metric(String label, String value, Color color) => Text.rich(
    TextSpan(
      style: const TextStyle(color: _muted, fontSize: 13, height: 1.25),
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: value == '—' ? _muted : color,
          ),
        ),
      ],
    ),
  );
}

class _ZeroAxis extends CustomPainter {
  const _ZeroAxis();
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    canvas.drawLine(
      Offset(center, 0),
      Offset(center, size.height),
      Paint()..color = _axisColor,
    );
  }

  @override
  bool shouldRepaint(_ZeroAxis old) => false;
}

class _ProfitBar extends CustomPainter {
  const _ProfitBar(this.fraction, this.color);
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (fraction == 0) return;
    final center = size.width / 2;
    final end = center + center * fraction;
    canvas.drawRect(
      Rect.fromPoints(Offset(center, 1), Offset(end, size.height - 1)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ProfitBar old) =>
      fraction != old.fraction || color != old.color;
}
