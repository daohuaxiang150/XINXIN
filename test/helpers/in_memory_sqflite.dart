import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:sqflite/sqflite.dart' as sqf;
import 'package:sqlite3/open.dart' as sqlite_open;
import 'package:sqlite3/sqlite3.dart' as sqlite3;

bool _sqliteOverrideConfigured = false;

void _ensureWindowsSqliteConfigured() {
  if (_sqliteOverrideConfigured || !Platform.isWindows) return;
  _sqliteOverrideConfigured = true;
  sqlite_open.open.overrideFor(sqlite_open.OperatingSystem.windows, () {
    const candidates = [
      'sqlite3.dll',
      r'D:\apps\anaconda3\Library\bin\sqlite3.dll',
      r'C:\Windows\System32\winsqlite3.dll',
    ];
    for (final path in candidates) {
      if (path == 'sqlite3.dll' || File(path).existsSync()) {
        try {
          return ffi.DynamicLibrary.open(path);
        } catch (_) {
          // Try next candidate.
        }
      }
    }
    return ffi.DynamicLibrary.open('sqlite3.dll');
  });
}

/// Lightweight in-memory `sqflite.Database` adapter backed by real `sqlite3`,
/// enabling full SQL/migration/transaction tests under desktop `flutter test`.
class InMemorySqfliteDatabase implements sqf.Database {
  InMemorySqfliteDatabase._(this._raw);

  factory InMemorySqfliteDatabase.open() {
    _ensureWindowsSqliteConfigured();
    final raw = sqlite3.sqlite3.openInMemory();
    raw.execute('PRAGMA foreign_keys = ON');
    return InMemorySqfliteDatabase._(raw);
  }

  final sqlite3.Database _raw;
  bool _open = true;

  @override
  bool get isOpen => _open;

  @override
  String get path => ':memory:';

  @override
  sqf.Database get database => this;

  @override
  Future<void> close() async {
    if (!_open) return;
    _raw.dispose();
    _open = false;
  }

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    if (arguments == null || arguments.isEmpty) {
      _raw.execute(sql);
    } else {
      _raw.execute(sql, arguments);
    }
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    final rs = arguments == null || arguments.isEmpty
        ? _raw.select(sql)
        : _raw.select(sql, arguments);
    return [
      for (final row in rs)
        {for (final col in rs.columnNames) col: row[col]},
    ];
  }

  @override
  Future<int> rawInsert(String sql, [List<Object?>? arguments]) async {
    await execute(sql, arguments);
    return _raw.lastInsertRowId;
  }

  @override
  Future<int> rawUpdate(String sql, [List<Object?>? arguments]) async {
    await execute(sql, arguments);
    return _raw.updatedRows;
  }

  @override
  Future<int> rawDelete(String sql, [List<Object?>? arguments]) async {
    await execute(sql, arguments);
    return _raw.updatedRows;
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    sqf.ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final conflict = _conflictSql(conflictAlgorithm);
    final cols = values.keys.toList(growable: false);
    final placeholders = List.filled(cols.length, '?').join(', ');
    final sql =
        'INSERT$conflict INTO $table (${cols.join(', ')}) VALUES ($placeholders)';
    return rawInsert(sql, [for (final col in cols) values[col]]);
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) {
    final buf = StringBuffer('SELECT ');
    if (distinct == true) buf.write('DISTINCT ');
    buf.write(columns == null || columns.isEmpty ? '*' : columns.join(', '));
    buf.write(' FROM $table');
    if (where != null && where.isNotEmpty) buf.write(' WHERE $where');
    if (groupBy != null && groupBy.isNotEmpty) buf.write(' GROUP BY $groupBy');
    if (having != null && having.isNotEmpty) buf.write(' HAVING $having');
    if (orderBy != null && orderBy.isNotEmpty) buf.write(' ORDER BY $orderBy');
    if (limit != null) buf.write(' LIMIT $limit');
    if (offset != null) buf.write(' OFFSET $offset');
    return rawQuery(buf.toString(), whereArgs);
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    sqf.ConflictAlgorithm? conflictAlgorithm,
  }) {
    final conflict = _conflictSql(conflictAlgorithm);
    final cols = values.keys.toList(growable: false);
    final sets = cols.map((c) => '$c = ?').join(', ');
    final sql = StringBuffer('UPDATE$conflict $table SET $sets');
    final args = <Object?>[for (final c in cols) values[c]];
    if (where != null && where.isNotEmpty) {
      sql.write(' WHERE $where');
      if (whereArgs != null) args.addAll(whereArgs);
    }
    return rawUpdate(sql.toString(), args);
  }

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) {
    final sql = StringBuffer('DELETE FROM $table');
    if (where != null && where.isNotEmpty) {
      sql.write(' WHERE $where');
    }
    return rawDelete(sql.toString(), whereArgs);
  }

  @override
  sqf.Batch batch() => _InMemoryBatch(this);

  @override
  Future<T> transaction<T>(
    Future<T> Function(sqf.Transaction txn) action, {
    bool? exclusive,
  }) async {
    _raw.execute('BEGIN');
    try {
      final result = await action(_InMemoryTransaction(this));
      _raw.execute('COMMIT');
      return result;
    } catch (_) {
      _raw.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<T> readTransaction<T>(
    Future<T> Function(sqf.Transaction txn) action,
  ) => transaction(action);

  @override
  Future<sqf.QueryCursor> queryCursor(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
    int? bufferSize,
  }) => throw UnimplementedError();

  @override
  Future<sqf.QueryCursor> rawQueryCursor(
    String sql,
    List<Object?>? arguments, {
    int? bufferSize,
  }) => throw UnimplementedError();

  @override
  Future<T> devInvokeMethod<T>(String method, [Object? arguments]) =>
      throw UnimplementedError();

  @override
  Future<T> devInvokeSqlMethod<T>(
    String method,
    String sql, [
    List<Object?>? arguments,
  ]) => throw UnimplementedError();

  static String _conflictSql(sqf.ConflictAlgorithm? algorithm) {
    return switch (algorithm) {
      sqf.ConflictAlgorithm.replace => ' OR REPLACE',
      sqf.ConflictAlgorithm.ignore => ' OR IGNORE',
      sqf.ConflictAlgorithm.abort => ' OR ABORT',
      sqf.ConflictAlgorithm.fail => ' OR FAIL',
      sqf.ConflictAlgorithm.rollback => ' OR ROLLBACK',
      null => '',
    };
  }
}

class _InMemoryTransaction implements sqf.Transaction {
  _InMemoryTransaction(this._db);

  final InMemorySqfliteDatabase _db;

  @override
  sqf.Database get database => _db;

  @override
  sqf.Batch batch() => _db.batch();

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) =>
      _db.delete(table, where: where, whereArgs: whereArgs);

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) =>
      _db.execute(sql, arguments);

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    sqf.ConflictAlgorithm? conflictAlgorithm,
  }) => _db.insert(
    table,
    values,
    nullColumnHack: nullColumnHack,
    conflictAlgorithm: conflictAlgorithm,
  );

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) => _db.query(
    table,
    distinct: distinct,
    columns: columns,
    where: where,
    whereArgs: whereArgs,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
  );

  @override
  Future<sqf.QueryCursor> queryCursor(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
    int? bufferSize,
  }) => throw UnimplementedError();

  @override
  Future<int> rawDelete(String sql, [List<Object?>? arguments]) =>
      _db.rawDelete(sql, arguments);

  @override
  Future<int> rawInsert(String sql, [List<Object?>? arguments]) =>
      _db.rawInsert(sql, arguments);

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) => _db.rawQuery(sql, arguments);

  @override
  Future<sqf.QueryCursor> rawQueryCursor(
    String sql,
    List<Object?>? arguments, {
    int? bufferSize,
  }) => throw UnimplementedError();

  @override
  Future<int> rawUpdate(String sql, [List<Object?>? arguments]) =>
      _db.rawUpdate(sql, arguments);

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    sqf.ConflictAlgorithm? conflictAlgorithm,
  }) => _db.update(
    table,
    values,
    where: where,
    whereArgs: whereArgs,
    conflictAlgorithm: conflictAlgorithm,
  );
}

class _InMemoryBatch implements sqf.Batch {
  _InMemoryBatch(this._db);

  final InMemorySqfliteDatabase _db;
  final List<Future<Object?> Function()> _ops = [];

  @override
  int get length => _ops.length;

  @override
  void execute(String sql, [List<Object?>? arguments]) {
    _ops.add(() async {
      await _db.execute(sql, arguments);
      return null;
    });
  }

  @override
  void insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    sqf.ConflictAlgorithm? conflictAlgorithm,
  }) {
    _ops.add(
      () => _db.insert(
        table,
        values,
        nullColumnHack: nullColumnHack,
        conflictAlgorithm: conflictAlgorithm,
      ),
    );
  }

  @override
  void query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) {
    _ops.add(
      () => _db.query(
        table,
        distinct: distinct,
        columns: columns,
        where: where,
        whereArgs: whereArgs,
        groupBy: groupBy,
        having: having,
        orderBy: orderBy,
        limit: limit,
        offset: offset,
      ),
    );
  }

  @override
  void rawDelete(String sql, [List<Object?>? arguments]) {
    _ops.add(() => _db.rawDelete(sql, arguments));
  }

  @override
  void rawInsert(String sql, [List<Object?>? arguments]) {
    _ops.add(() => _db.rawInsert(sql, arguments));
  }

  @override
  void rawQuery(String sql, [List<Object?>? arguments]) {
    _ops.add(() => _db.rawQuery(sql, arguments));
  }

  @override
  void rawUpdate(String sql, [List<Object?>? arguments]) {
    _ops.add(() => _db.rawUpdate(sql, arguments));
  }

  @override
  void update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    sqf.ConflictAlgorithm? conflictAlgorithm,
  }) {
    _ops.add(
      () => _db.update(
        table,
        values,
        where: where,
        whereArgs: whereArgs,
        conflictAlgorithm: conflictAlgorithm,
      ),
    );
  }

  @override
  void delete(String table, {String? where, List<Object?>? whereArgs}) {
    _ops.add(() => _db.delete(table, where: where, whereArgs: whereArgs));
  }

  @override
  Future<List<Object?>> commit({
    bool? exclusive,
    bool? noResult,
    bool? continueOnError,
  }) async {
    final results = <Object?>[];
    for (final op in _ops) {
      results.add(await op());
    }
    return noResult == true ? const [] : results;
  }

  @override
  Future<List<Object?>> apply({bool? noResult, bool? continueOnError}) =>
      commit(noResult: noResult, continueOnError: continueOnError);
}
