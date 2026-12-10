// 性情：从用户口述的赛前选择算两个数。
// 逆反率 = 离开次选的比例；一致性 = 同一局面里最常见做法所占的比例。
// 局面 = 「你大概会选」流程走的分支 + 盈亏对次选的态度（和 pick_stats.py 同一口径）。
// 记录来自 data/pick_records.dart（由 pick_stats.py 生成）。这里只描述用户自己的选择，
// 不预测赛果，也不改动「你大概会选」。
import 'observation_view.dart';
import 'trend_vote.dart';

const pickActions = ['跟次选', '改平', '改另一边'];

class PickRecord {
  const PickRecord(
    this.matchId,
    this.day,
    this.name,
    this.situation,
    this.alternative,
    this.pick,
    this.result,
  );
  final String matchId, day, name, situation;

  /// 0 主胜 1 平 2 客胜；result 为 null 表示还没有赛果。
  final int alternative, pick;
  final int? result;

  /// 0 跟次选，1 改平，2 改另一边。
  int get action => pick == alternative ? 0 : (pick == 1 ? 1 : 2);
  bool get settled => result != null;
  bool get hit => result == pick;
  bool get alternativeHit => result == alternative;
}

/// 这场比赛属于哪种局面；没有次选（未入选平或缺均赔）时为 null。
String? mySituation(Json row) {
  final read = myRead(row);
  if (read.alternative == null) return null;
  final branch = read.note.contains('势均力敌')
      ? '势均力敌'
      : read.note.contains('相信强队')
      ? '次选低于1.8'
      : '其它';
  final profit = read.doubts.where((d) => d.name == '盈亏').firstOrNull?.lean;
  return '$branch｜盈亏${switch (profit) {
    -1 => '反对',
    1 => '支持',
    0 => '看不清',
    _ => '缺',
  }}';
}

class ActionTally {
  const ActionTally(this.count, this.settled, this.hits);
  final int count, settled, hits;
}

class Temperament {
  Temperament(this.records);
  final List<PickRecord> records;

  Iterable<PickRecord> get _done => records.where((r) => r.settled);
  int get total => records.length;
  int get settled => _done.length;
  int get left => records.where((r) => r.action != 0).length;
  int get hits => _done.where((r) => r.hit).length;
  int get alternativeHits => _done.where((r) => r.alternativeHit).length;

  /// 离开次选的比例（0–1）；没有记录时为 null。
  double? get contrarianRate => total == 0 ? null : left / total;

  List<PickRecord> inSituation(String? situation) => [
    for (final r in records)
      if (r.situation == situation) r,
  ];

  static List<ActionTally> tallies(List<PickRecord> rows) => [
    for (var a = 0; a < 3; a++)
      ActionTally(
        rows.where((r) => r.action == a).length,
        rows.where((r) => r.action == a && r.settled).length,
        rows.where((r) => r.action == a && r.hit).length,
      ),
  ];

  /// 最常见的做法；并列或没有记录时为 null。
  static int? usual(List<PickRecord> rows) {
    final counts = [for (final t in tallies(rows)) t.count];
    final top = counts.reduce((a, b) => a > b ? a : b);
    if (top == 0 || counts.where((c) => c == top).length > 1) return null;
    return counts.indexOf(top);
  }

  static int _top(List<PickRecord> rows) =>
      tallies(rows).map((t) => t.count).reduce((a, b) => a > b ? a : b);

  /// 两场以上的局面里，最常见做法的场次 / 这些局面的总场次。
  ({int same, int total}) get consistency {
    var same = 0, all = 0;
    for (final s in {for (final r in records) r.situation}) {
      final rows = inSituation(s);
      if (rows.length < 2) continue;
      same += _top(rows);
      all += rows.length;
    }
    return (same: same, total: all);
  }
}
