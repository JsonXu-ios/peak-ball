import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show min;
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/observation_view.dart'
    show ObservationView, sportteryCardValues, tightenDrawSelection;
import '../models/trend_vote.dart' show trendRule, trendSummary;
import 'team_logos.dart';

abstract class ObservationRepository extends ChangeNotifier {
  static const defaultServer = 'http://192.168.22.22:28080';
  String get serverUrl;
  List<Map<String, dynamic>> get matches;
  bool get isSyncing;
  int get completed;
  int get total;
  String? get lastError;
  DateTime? get lastSync;
  String? get modelVersion;
  Future<void> setServer(String input);
  Future<void> sync();
  void cancelSync();
  Future<Map<String, dynamic>?> matchDetails(String id);
  Future<Uint8List?> teamLogo(String source);
  String? get logoProgress;
  String get syncStatus => '正在下载并校验 $completed / $total 场变更';

  /// 入选平收缩开关；关闭即恢复原样。
  bool get tightenSelection => tightenDrawSelection;
  Future<void> setTightenSelection(bool value) async {
    tightenDrawSelection = value;
    notifyListeners();
  }
}

/// Downloaded records are staged in SQLite and verified against the immutable
/// server manifest. No visible cache changes until every record is complete.
class OfflineRepository extends ObservationRepository {
  OfflineRepository._(this._db, this._clientFactory);
  final Database _db;
  final http.Client Function() _clientFactory;
  late final _logos = TeamLogoCache(_db, _clientFactory);
  @override
  String? logoProgress;
  @override
  String syncStatus = '';
  String? _snapshot;
  Future<void>? _logoTask;
  @override
  Future<Uint8List?> teamLogo(String source) => _logos.read(serverUrl, source);
  http.Client? _activeClient;
  _SyncCancellation? _cancel;
  int _generation = 0;
  bool _closed = false;
  bool _committing = false;

  @override
  String serverUrl = ObservationRepository.defaultServer;
  @override
  List<Map<String, dynamic>> matches = const [];
  @override
  bool isSyncing = false;
  @override
  int completed = 0;
  @override
  int total = 0;
  @override
  String? lastError;
  @override
  DateTime? lastSync;
  @override
  String? modelVersion;

  static Future<OfflineRepository> open({
    String? databasePath,
    DatabaseFactory? factory,
    http.Client Function()? clientFactory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final path =
        databasePath ??
        p.join(await dbFactory.getDatabasesPath(), 'xiaoyuanbao.db');
    final db = await dbFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) await TeamLogoCache.createTable(db);
        },
        onCreate: (db, _) async {
          await TeamLogoCache.createTable(db);
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE servers (server TEXT PRIMARY KEY, snapshot TEXT NOT NULL, model TEXT NOT NULL, synced TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE records (server TEXT NOT NULL, id TEXT NOT NULL, revision TEXT NOT NULL, payload TEXT NOT NULL, view TEXT NOT NULL, PRIMARY KEY(server,id))',
          );
          await db.execute(
            'CREATE TABLE staged (token TEXT NOT NULL, id TEXT NOT NULL, revision TEXT NOT NULL, payload TEXT NOT NULL, view TEXT NOT NULL, PRIMARY KEY(token,id))',
          );
          await db.execute(
            'CREATE TABLE manifest_entries (token TEXT NOT NULL, id TEXT NOT NULL, revision TEXT NOT NULL, PRIMARY KEY(token,id))',
          );
        },
      ),
    );
    final repo = OfflineRepository._(
      db,
      clientFactory ??
          () => IOClient(
            HttpClient()..connectionTimeout = const Duration(seconds: 8),
          ),
    );
    await db.delete(
      'staged',
      where: "token NOT LIKE 'http://%' AND token NOT LIKE 'https://%'",
    );
    await db.delete('manifest_entries');
    final settings = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['server'],
    );
    if (settings.isNotEmpty) {
      repo.serverUrl = settings.single['value'] as String;
    }
    final tighten = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['tightenSelection'],
    );
    tightenDrawSelection = tighten.isNotEmpty && tighten.single['value'] == '1';
    await repo._load();
    repo._scheduleViewUpgrade();
    return repo;
  }

  static String normalizeServer(String input) {
    var value = input.trim();
    if (value.isEmpty) throw const FormatException('请输入局域网后台地址');
    if (!value.contains('://')) value = 'http://$value';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/', '/api', '/api/'].contains(uri.path)) {
      throw const FormatException('请输入有效的局域网后台地址');
    }
    return uri
        .replace(path: '', query: null, fragment: null)
        .toString()
        .replaceFirst(RegExp(r'/$'), '');
  }

  @override
  Future<void> setTightenSelection(bool value) async {
    await _db.insert('settings', {
      'key': 'tightenSelection',
      'value': value ? '1' : '0',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await super.setTightenSelection(value);
  }

  @override
  Future<void> setServer(String input) async {
    final normalized = normalizeServer(input);
    if (normalized == serverUrl) return;
    cancelSync();
    logoProgress = null;
    serverUrl = normalized;
    lastError = null;
    await _db.insert('settings', {
      'key': 'server',
      'value': serverUrl,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _load();
    _notify();
    _scheduleViewUpgrade();
  }

  Future<void>? _viewUpgrade;
  @visibleForTesting
  Future<void> get viewUpgrade => _viewUpgrade ?? Future.value();

  /// 旧版缓存的卡片数据没有三路投票结果，或投票规则已更新（trendRule）。从本机已保存的明细补算一次，
  /// 不联网；按 revision 写回，避免覆盖同步期间刚换上的新记录。
  void _scheduleViewUpgrade() {
    _viewUpgrade ??= _upgradeViews().whenComplete(() => _viewUpgrade = null);
  }

  Future<void> _upgradeViews() async {
    final server = serverUrl;
    try {
      final pending = {
        for (final row in await _db.query(
          'records',
          columns: ['id'],
          where: 'server=? AND view NOT LIKE ?',
          whereArgs: [server, '%"rule":"$trendRule"%'],
        ))
          row['id'] as String,
      };
      if (pending.isEmpty) return;
      // 最近的比赛先补，打开就能看到；其余在后台慢慢补。
      final ids = [
        for (final row in matches.reversed)
          if (pending.remove(row['matchId'])) row['matchId'] as String,
        ...pending,
      ];
      for (var start = 0; start < ids.length; start += 100) {
        if (_closed || server != serverUrl) return;
        final chunk = ids.sublist(start, min(start + 100, ids.length));
        final rows = await _db.query(
          'records',
          columns: ['id', 'revision', 'payload'],
          where:
              'server=? AND id IN (${List.filled(chunk.length, '?').join(',')})',
          whereArgs: [server, ...chunk],
        );
        final views = await _rebuildViewsInIsolate([
          for (final r in rows)
            [
              r['id'] as String,
              r['revision'] as String,
              r['payload'] as String,
            ],
        ]);
        if (_closed || server != serverUrl) return;
        final batch = _db.batch();
        for (final v in views) {
          batch.update(
            'records',
            {'view': v[2]},
            where: 'server=? AND id=? AND revision=?',
            whereArgs: [server, v[0], v[1]],
          );
        }
        final counts = await batch.commit();
        if (_closed || server != serverUrl) return;
        // 只替换确实写回的记录（同步期间被新版本替换的跳过），并立即刷新列表。
        final updated = <String, Map<String, dynamic>>{
          for (var i = 0; i < views.length; i++)
            if (counts[i] == 1) views[i][0]: _object(jsonDecode(views[i][2])),
        };
        if (updated.isEmpty) continue;
        matches = [for (final row in matches) updated[row['matchId']] ?? row];
        _notify();
      }
    } catch (_) {
      // 补算失败不影响已有缓存；下次打开 App 会再试。
    }
  }

  static Future<List<List<String>>> _rebuildViewsInIsolate(
    List<List<String>> rows,
  ) => Isolate.run(() => _rebuildViews(rows));

  static List<List<String>> _rebuildViews(List<List<String>> rows) {
    final out = <List<String>>[];
    for (final r in rows) {
      try {
        out.add([
          r[0],
          r[1],
          jsonEncode(_compactView(_object(jsonDecode(r[2])))),
        ]);
      } catch (_) {
        // 单场明细损坏时保留原卡片数据。
      }
    }
    return out;
  }

  Future<void> _load({
    List<String>? changed,
    Map<String, String>? entries,
  }) async {
    final server = serverUrl;
    final meta = await _db.query(
      'servers',
      where: 'server = ?',
      whereArgs: [server],
    );
    final views = <Map<String, dynamic>>[];
    void addRows(List<Map<String, Object?>> rows) {
      for (final row in rows) {
        views.add(_object(jsonDecode(row['view'] as String)));
      }
    }

    if (entries != null && changed != null && changed.length < matches.length) {
      final replaced = changed.toSet();
      views.addAll(
        matches.where(
          (row) =>
              entries.containsKey(row['matchId']) &&
              !replaced.contains(row['matchId']),
        ),
      );
      for (var start = 0; start < changed.length; start += 200) {
        final ids = changed.skip(start).take(200).toList();
        final slots = List.filled(ids.length, '?').join(',');
        addRows(
          await _db.query(
            'records',
            columns: ['view'],
            where: 'server=? AND id IN ($slots)',
            whereArgs: [server, ...ids],
          ),
        );
      }
    } else {
      addRows(
        await _db.query(
          'records',
          columns: ['view'],
          where: 'server=?',
          whereArgs: [server],
        ),
      );
    }
    if (server != serverUrl || _closed) return;
    _snapshot = meta.isEmpty ? null : meta.single['snapshot'] as String;
    lastSync = meta.isEmpty
        ? null
        : DateTime.tryParse(meta.single['synced'] as String);
    modelVersion = meta.isEmpty ? null : meta.single['model'] as String;
    matches = views
      ..sort(
        (a, b) => '${a['matchTime'] ?? ''}|${a['matchId']}'.compareTo(
          '${b['matchTime'] ?? ''}|${b['matchId']}',
        ),
      );
  }

  @override
  Future<Map<String, dynamic>?> matchDetails(String id) async {
    final rows = await _db.query(
      'records',
      columns: ['payload'],
      where: 'server = ? AND id = ?',
      whereArgs: [serverUrl, id],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : _object(jsonDecode(rows.single['payload'] as String));
  }

  @override
  Future<void> sync() async {
    if (isSyncing || _closed) return;
    if (serverUrl.isEmpty) {
      lastError = '请先设置局域网后台地址';
      _notify();
      return;
    }
    final generation = ++_generation;
    final server = serverUrl;
    final token = '${DateTime.now().microsecondsSinceEpoch}-$generation';
    final client = _clientFactory();
    final cancel = _SyncCancellation();
    _activeClient = client;
    _cancel = cancel;
    isSyncing = true;
    completed = 0;
    total = 0;
    logoProgress = null;
    syncStatus = '正在等待后台检查比赛是否有更新…';
    lastError = null;
    _notify();
    void check() {
      if (_closed ||
          generation != _generation ||
          cancel.isCompleted ||
          server != serverUrl) {
        throw const _SyncCancelled();
      }
    }

    var committed = false;
    try {
      final manifest = await _post(
        client,
        server,
        '/api/mobile/sync/manifest',
        {},
        cancel,
        const Duration(minutes: 11),
        24 << 20,
        knownSnapshot: _snapshot,
      );
      check();
      if (manifest['unchanged'] == true) {
        if (_snapshot == null ||
            manifest['schema'] != 1 ||
            manifest['snapshot'] != _snapshot ||
            manifest['modelVersion'] != modelVersion ||
            manifest['total'] != matches.length) {
          throw const FormatException('后台返回的快照与本地缓存不一致');
        }
        final now = DateTime.now().toUtc();
        await _db.update(
          'servers',
          {'synced': now.toIso8601String()},
          where: 'server=? AND snapshot=?',
          whereArgs: [server, _snapshot],
        );
        check();
        lastSync = now;
        committed = true;
        return;
      }
      syncStatus = '正在比对手机已缓存的比赛…';
      _notify();
      if (manifest['schema'] != 1 ||
          manifest['scheduleTimezone'] != 'Asia/Shanghai' ||
          !_hash(manifest['snapshot']) ||
          manifest['modelVersion'] is! String ||
          manifest['entries'] is! List ||
          manifest['total'] != (manifest['entries'] as List).length) {
        throw const FormatException('后台离线数据格式不兼容，请更新后台');
      }
      final entries = <String, String>{};
      for (final raw in manifest['entries'] as List) {
        final item = _object(raw);
        final id = item['matchId'];
        final revision = item['revision'];
        if (id is! String ||
            id.isEmpty ||
            id.length > 128 ||
            !_hash(revision) ||
            entries.containsKey(id)) {
          throw const FormatException('离线清单包含无效或重复比赛');
        }
        entries[id] = revision as String;
      }
      final oldRows = await _db.query(
        'records',
        columns: ['id', 'revision'],
        where: 'server = ?',
        whereArgs: [server],
      );
      final old = {
        for (final r in oldRows) r['id'] as String: r['revision'] as String,
      };
      final changed = entries.keys
          .where((id) => old[id] != entries[id])
          .toList();
      check();
      if (changed.isEmpty && entries.length == old.length && lastSync != null) {
        final now = DateTime.now().toUtc();
        await _db.transaction((txn) async {
          check();
          await txn.update(
            'servers',
            {
              'snapshot': manifest['snapshot'],
              'model': manifest['modelVersion'],
              'synced': now.toIso8601String(),
            },
            where: 'server=?',
            whereArgs: [server],
          );
          await txn.delete('staged', where: 'token=?', whereArgs: [server]);
          check();
        });
        check();
        lastSync = now;
        _snapshot = manifest['snapshot'] as String;
        modelVersion = manifest['modelVersion'] as String;
        committed = true;
        return;
      }
      final partial = await _db.query(
        'staged',
        columns: ['id', 'revision'],
        where: 'token = ?',
        whereArgs: [server],
      );
      final saved = {for (final row in partial) row['id']: row['revision']};
      final needed = changed.where((id) => saved[id] != entries[id]).toList();
      check();
      total = changed.length;
      completed = total - needed.length;
      syncStatus = '正在下载并校验 $completed / $total 场变更';
      _notify();
      final manifestBatch = _db.batch();
      for (final id in changed) {
        manifestBatch.insert('manifest_entries', {
          'token': token,
          'id': id,
          'revision': entries[id],
        });
      }
      await manifestBatch.commit(noResult: true);
      // 新后台在清单里给出单批上限（maxBatch），旧后台没有则沿用 20。
      // 多批并发下载；校验与解析放到后台 isolate，避免卡住界面。
      final batchSize = switch (manifest['maxBatch']) {
        final int n when n >= 1 && n <= 200 => n,
        _ => 20,
      };
      final snapshot = manifest['snapshot'] as String;
      final chunks = [
        for (var offset = 0; offset < needed.length; offset += batchSize)
          needed.sublist(offset, min(offset + batchSize, needed.length)),
      ];
      var next = 0;
      Object? failure;
      StackTrace? failureTrace;
      Future<void> worker() async {
        while (failure == null && next < chunks.length) {
          final ids = chunks[next++];
          try {
            check();
            final bytes = await _postBytes(
              client,
              server,
              '/api/mobile/sync/batch',
              {'snapshot': snapshot, 'ids': ids},
              cancel,
              const Duration(minutes: 2),
              64 << 20,
            );
            check();
            final rows = await _verifyInIsolate(bytes, snapshot, ids, {
              for (final id in ids) id: entries[id]!,
            });
            check();
            final batch = _db.batch();
            for (final row in rows) {
              batch.insert('staged', {
                'token': server,
                ...row,
              }, conflictAlgorithm: ConflictAlgorithm.replace);
            }
            await batch.commit(noResult: true);
            check();
            completed += ids.length;
            syncStatus = '正在下载并校验 $completed / $total 场变更';
            _notify();
          } catch (error, trace) {
            // 已在途的其他批次照常完成并落盘，便于下次续传；之后再抛出首个错误。
            failure ??= error;
            failureTrace ??= trace;
          }
        }
      }

      await Future.wait([
        for (var i = 0; i < min(_syncConcurrency, chunks.length); i++) worker(),
      ]);
      if (failure != null) Error.throwWithStackTrace(failure!, failureTrace!);
      check();
      final synced = DateTime.now().toUtc().toIso8601String();
      // The final SQLite commit is indivisible. Cancellation is available while
      // downloading, but cannot report "cancelled" after that commit succeeds.
      syncStatus = '正在保存已校验的比赛…';
      _notify();
      _committing = true;
      await _db.transaction((txn) async {
        check();
        await txn.rawInsert(
          'INSERT OR REPLACE INTO records(server,id,revision,payload,view) SELECT ?,s.id,s.revision,s.payload,s.view FROM staged s JOIN manifest_entries m ON m.id=s.id AND m.revision=s.revision WHERE s.token=? AND m.token=?',
          [server, server, token],
        );
        final deletions = txn.batch();
        for (final id in old.keys.where((id) => !entries.containsKey(id))) {
          deletions.delete(
            'records',
            where: 'server=? AND id=?',
            whereArgs: [server, id],
          );
        }
        await deletions.commit(noResult: true);
        final actual = Sqflite.firstIntValue(
          await txn.rawQuery('SELECT COUNT(*) FROM records WHERE server=?', [
            server,
          ]),
        );
        final verified = Sqflite.firstIntValue(
          await txn.rawQuery(
            'SELECT COUNT(*) FROM records r JOIN manifest_entries m ON r.id=m.id AND r.revision=m.revision WHERE r.server=? AND m.token=?',
            [server, token],
          ),
        );
        if (actual != entries.length || verified != changed.length) {
          throw const FormatException('缓存数量校验失败');
        }
        await txn.delete('staged', where: 'token=?', whereArgs: [server]);
        await txn.insert('servers', {
          'server': server,
          'snapshot': manifest['snapshot'],
          'model': manifest['modelVersion'],
          'synced': synced,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        check();
      });
      committed = true;
      _snapshot = manifest['snapshot'] as String;
      if (changed.isEmpty && entries.length == old.length) {
        lastSync = DateTime.parse(synced);
        modelVersion = manifest['modelVersion'] as String;
      } else {
        await _load(changed: changed, entries: entries);
      }
    } on _SyncCancelled {
      if (generation == _generation) lastError = '同步已取消，原缓存已保留';
    } catch (error) {
      if (generation == _generation) {
        lastError = committed
            ? '数据已保存，但页面载入失败，请重新打开 App'
            : error is FormatException
            ? error.message.toString()
            : error is TimeoutException
            ? '连接超时，请检查同一局域网、后台地址和防火墙；原缓存已保留'
            : error is http.ClientException || error is SocketException
            ? '连接中断：$server。请确认手机连接同一局域网后重试，已校验比赛可续传。'
            : '同步失败：$error；已保存的比赛可继续使用';
      }
    } finally {
      if (generation == _generation) _committing = false;
      client.close();
      if (!_closed) {
        await _db.delete(
          'manifest_entries',
          where: 'token = ?',
          whereArgs: [token],
        );
      }
      if (generation == _generation) {
        isSyncing = false;
        _activeClient = null;
        _cancel = null;
        _notify();
        if (committed && !_closed) {
          _logoTask = _cacheLogos(server, generation);
        }
      }
    }
  }

  Future<void> _cacheLogos(String server, int generation) async {
    bool active() =>
        !_closed && generation == _generation && server == serverUrl;
    try {
      await _logos.prefetch(server, matches, active, (done, total) {
        if (!active()) return;
        logoProgress = '比赛已同步 · 后台缓存队徽 $done / $total';
        _notify();
      });
    } catch (_) {
      // Missing logos remain available for on-demand loading and later retries.
    } finally {
      if (active() && logoProgress != null) {
        logoProgress = null;
        _notify();
      }
    }
  }

  @override
  void cancelSync() {
    if (_committing) return;
    if (_cancel?.isCompleted == false) _cancel!.complete();
    _activeClient?.close();
    _activeClient = null;
    if (isSyncing) {
      ++_generation;
      isSyncing = false;
      logoProgress = null;
      lastError = '同步已取消，原缓存已保留';
      _notify();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    cancelSync();
    _closed = true;
    _logos.close();
    await _logoTask;
    await _db.close();
    super.dispose();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  static bool _hash(Object? value) =>
      value is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(value);
  static Map<String, dynamic> _object(Object? value) {
    if (value is! Map) throw const FormatException('后台返回的数据不是对象');
    return Map<String, dynamic>.from(value);
  }

  static Map<String, dynamic> _compactView(Map<String, dynamic> source) {
    // Only fields needed by collapsed cards are materialized in memory. Details
    // (including full historical arrays) are read from payload on expansion.
    final result = _pick(source, [
      'matchId',
      'jingcaiId',
      'date',
      'matchTime',
      'league',
      'home',
      'guest',
      'homeLogo',
      'guestLogo',
      'homeScore',
      'awayScore',
      'status',
      'displayState',
      'settled',
      'regulationSettled',
      'singleSpf',
      'singleRqspf',
      'frozenDrawSignal',
      'nonSportterySignal',
      'scoreRecommendation',
    ]);
    for (final key in ['homeRecent', 'awayRecent', 'headToHead']) {
      result[key] = _pick(source[key], ['sample', 'draws']);
    }
    result['secondaryEnhanced'] = ObservationView(source).secondaryEnhanced;
    result['trend'] = trendSummary(source);
    result['secondaryDecision'] = _pick(source['secondaryDecision'], [
      'version',
      'threshold',
      'minimumHeadToHead',
      'headToHeadSample',
      'decision',
    ]);
    result['totalsPrediction'] = _pick(source['totalsPrediction'], [
      'state',
      'modelVersion',
      'direction',
      'line',
      'overWater',
      'underWater',
    ]);
    final analysis = _map(source['frontendAnalysis']);
    final card = sportteryCardValues(source);
    result['sportteryCard'] = {
      'odds': card.odds,
      'simulatedShares': card.simulatedShares,
    };
    result['frontendAnalysis'] = {
      ..._pick(analysis, [
        'winProbability',
        'drawProbability',
        'loseProbability',
        'averageEuroOdds',
      ]),
      'localMarket': _pick(analysis['localMarket'], [
        'key',
        'odds',
        'oddsAvailable',
      ]),
    };
    result['companyQuotes'] = source['companyQuotes'] is List
        ? (source['companyQuotes'] as List).map((raw) {
            final quote = _map(raw);
            return {
              'key': quote['key'],
              'euroOdds': _pick(quote['euroOdds'], ['latest']),
            };
          }).toList()
        : [];
    final summary = _map(_map(source['history'])['leagueSummary']);
    result['history'] = {
      'leagueSummary': {
        for (final side in ['home', 'guest'])
          side: {
            'all': _pick(_map(summary[side])['all'], [
              'rank',
              'game',
              'point',
              'totalScore',
              'score',
              'points',
              'integral',
            ]),
          },
      },
    };
    return result;
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is String) {
      try {
        value = jsonDecode(value);
      } catch (_) {
        return {};
      }
    }
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  static Map<String, dynamic> _pick(Object? value, List<String> keys) {
    final source = _map(value);
    return {
      for (final key in keys)
        if (source.containsKey(key)) key: source[key],
    };
  }

  static const _syncConcurrency = 3;

  static Future<List<Map<String, String>>> _verifyInIsolate(
    Uint8List bytes,
    String snapshot,
    List<String> ids,
    Map<String, String> revisions,
  ) => Isolate.run(() => _verifyBatch(bytes, snapshot, ids, revisions));

  /// 解析并校验一批下载：快照一致、ID 不重不漏、SHA-256 与清单一致。
  static List<Map<String, String>> _verifyBatch(
    Uint8List bytes,
    String snapshot,
    List<String> ids,
    Map<String, String> revisions,
  ) {
    final response = _object(jsonDecode(utf8.decode(bytes)));
    if (response['snapshot'] != snapshot ||
        response['rows'] is! List ||
        (response['rows'] as List).length != ids.length) {
      throw const FormatException('下载的数据不属于当前快照');
    }
    final pending = ids.toSet();
    final out = <Map<String, String>>[];
    for (final raw in response['rows'] as List) {
      final row = _object(raw);
      final id = row['matchId'];
      final payload = row['payload'];
      if (id is! String ||
          !pending.remove(id) ||
          payload is! String ||
          row['revision'] != revisions[id] ||
          sha256.convert(utf8.encode(payload)).toString() != revisions[id]) {
        throw const FormatException('比赛数据校验失败，原缓存已保留');
      }
      final decoded = _object(jsonDecode(payload));
      if (decoded['matchId'] != id) {
        throw const FormatException('比赛编号与下载清单不一致');
      }
      out.add({
        'id': id,
        'revision': revisions[id]!,
        'payload': payload,
        'view': jsonEncode(_compactView(decoded)),
      });
    }
    if (pending.isNotEmpty) throw const FormatException('部分比赛尚未下载完成');
    return out;
  }

  static Future<Map<String, dynamic>> _post(
    http.Client client,
    String server,
    String path,
    Map<String, dynamic> body,
    _SyncCancellation cancel,
    Duration timeout,
    int maxBytes, {
    String? knownSnapshot,
  }) async => _object(
    jsonDecode(
      utf8.decode(
        await _postBytes(
          client,
          server,
          path,
          body,
          cancel,
          timeout,
          maxBytes,
          knownSnapshot: knownSnapshot,
        ),
      ),
    ),
  );

  static Future<Uint8List> _postBytes(
    http.Client client,
    String server,
    String path,
    Map<String, dynamic> body,
    _SyncCancellation cancel,
    Duration timeout,
    int maxBytes, {
    String? knownSnapshot,
  }) async {
    Future<Uint8List> request() async {
      final message = http.Request('POST', Uri.parse('$server$path'))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
      if (knownSnapshot != null) {
        message.headers['X-Mobile-Snapshot'] = knownSnapshot;
      }
      final response = await client.send(message);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('单批数据过大，原缓存已保留');
        }
        bytes.add(chunk);
      }
      if (response.statusCode == 410 || response.statusCode == 409) {
        throw const FormatException('后台快照已更新，请再次点击同步；原缓存已保留');
      }
      if (response.statusCode != 200) {
        throw FormatException('后台返回 ${response.statusCode}，请确认地址是支持离线同步的新后台');
      }
      return bytes.takeBytes();
    }

    return cancel.waitFor(request().timeout(timeout));
  }
}

// Only the current request needs a cancellation listener. Keeping a single
// unresolved Future for every batch can retain earlier decoded responses.
class _SyncCancellation {
  bool isCompleted = false;
  Completer<Never>? _pending;

  Future<T> waitFor<T>(Future<T> request) async {
    final pending = Completer<Never>();
    _pending = pending;
    try {
      final response = Future.any<T>([request, pending.future]);
      if (isCompleted) pending.completeError(const _SyncCancelled());
      return await response;
    } finally {
      _pending = null;
    }
  }

  void complete() {
    if (isCompleted) return;
    isCompleted = true;
    _pending?.completeError(const _SyncCancelled());
  }
}

class _SyncCancelled implements Exception {
  const _SyncCancelled();
}
