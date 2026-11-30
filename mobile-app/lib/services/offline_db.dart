import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/lead_model.dart';
import 'sqflite_init_stub.dart' if (dart.library.io) 'sqflite_init_io.dart';

class OfflineDb {
  OfflineDb._();
  static final OfflineDb instance = OfflineDb._();

  Database? _db;

  // In-memory store used seamlessly on Flutter Web (kIsWeb)
  final Map<String, LeadItem> _webLeadCache = {};
  final List<PendingSyncAction> _webSyncQueue = [];
  int _webQueueSeq = 1;
  final Map<String, int> _webSampleQuota = {};

  Future<Database> get database async {
    if (_db != null) return _db!;
    initDesktopSqliteIfNeeded();
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'pharmalead_offline.db');
    _db = await openDatabase(
      fullPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE cached_leads (
            id TEXT PRIMARY KEY,
            track_type TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_queue (
            local_id INTEGER PRIMARY KEY AUTOINCREMENT,
            action_type TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE sample_quota_cache (
            lead_id TEXT NOT NULL,
            product_id TEXT NOT NULL,
            packs_used INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (lead_id, product_id)
          )
        ''');
      },
    );
    return _db!;
  }

  Future<void> cacheLeads(List<LeadItem> leads) async {
    if (kIsWeb) {
      _webLeadCache.clear();
      for (final lead in leads) {
        _webLeadCache[lead.id] = lead;
      }
      return;
    }

    final db = await database;
    await db.delete('cached_leads');
    if (leads.isEmpty) return;
    final batch = db.batch();
    final now = DateTime.now().toUtc().toIso8601String();
    for (final lead in leads) {
      batch.insert(
        'cached_leads',
        {
          'id': lead.id,
          'track_type': lead.trackType,
          'payload_json': jsonEncode(lead.toJson()),
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> clearCachedLeads() async {
    if (kIsWeb) {
      _webLeadCache.clear();
      return;
    }
    final db = await database;
    await db.delete('cached_leads');
  }

  Future<List<LeadItem>> getCachedLeads({String? trackType}) async {
    if (kIsWeb) {
      final all = _webLeadCache.values.toList();
      if (trackType == null) return all;
      return all.where((l) => l.trackType == trackType).toList();
    }

    final db = await database;
    final rows = trackType == null
        ? await db.query('cached_leads')
        : await db.query(
            'cached_leads',
            where: 'track_type = ?',
            whereArgs: [trackType],
          );
    return rows
        .map((r) => LeadItem.fromJson(jsonDecode(r['payload_json'] as String)))
        .toList();
  }

  Future<int> enqueueAction(String actionType, Map<String, dynamic> payload) async {
    if (kIsWeb) {
      final id = _webQueueSeq++;
      _webSyncQueue.add(
        PendingSyncAction(
          localId: id,
          actionType: actionType,
          payload: Map<String, dynamic>.from(payload),
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
      return id;
    }

    final db = await database;
    return db.insert('sync_queue', {
      'action_type': actionType,
      'payload_json': jsonEncode(payload),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<PendingSyncAction>> getPendingActions() async {
    if (kIsWeb) {
      return List<PendingSyncAction>.from(_webSyncQueue);
    }

    final db = await database;
    final rows = await db.query('sync_queue', orderBy: 'local_id ASC');
    return rows
        .map(
          (r) => PendingSyncAction(
            localId: r['local_id'] as int,
            actionType: r['action_type'] as String,
            payload: jsonDecode(r['payload_json'] as String) as Map<String, dynamic>,
            createdAt: r['created_at'] as String,
          ),
        )
        .toList();
  }

  Future<void> removePendingAction(int localId) async {
    if (kIsWeb) {
      _webSyncQueue.removeWhere((item) => item.localId == localId);
      return;
    }

    final db = await database;
    await db.delete('sync_queue', where: 'local_id = ?', whereArgs: [localId]);
  }

  Future<int> getCachedSamplesUsed(String leadId, String productId) async {
    if (kIsWeb) {
      return _webSampleQuota['$leadId|$productId'] ?? 0;
    }

    final db = await database;
    final rows = await db.query(
      'sample_quota_cache',
      where: 'lead_id = ? AND product_id = ?',
      whereArgs: [leadId, productId],
    );
    if (rows.isEmpty) return 0;
    return (rows.first['packs_used'] as int?) ?? 0;
  }

  Future<void> incrementCachedSamplesUsed(
    String leadId,
    String productId,
    int packs,
  ) async {
    if (kIsWeb) {
      final key = '$leadId|$productId';
      _webSampleQuota[key] = (_webSampleQuota[key] ?? 0) + packs;
      return;
    }

    final db = await database;
    final current = await getCachedSamplesUsed(leadId, productId);
    await db.insert(
      'sample_quota_cache',
      {
        'lead_id': leadId,
        'product_id': productId,
        'packs_used': current + packs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
