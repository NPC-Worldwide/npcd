/// Generic SQLite database service for NPC mobile apps.
///
/// Provides the core `activity_history` and `conversation_history` tables
/// shared across NPC mobile clients, plus hooks for app-specific schemas.
library;

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

/// Base singleton database service for NPC mobile primitives.
///
/// Subclasses can override [dbName], [onCreateExtras], and [onUpgradeExtras]
/// to add app-specific tables without duplicating the core history schema.
class DatabaseService {
  static final DatabaseService _instance = DatabaseService.base();

  /// The singleton instance.
  static DatabaseService get instance => _instance;

  factory DatabaseService() => _instance;

  /// Subclass-accessible constructor used by the base singleton and by app
  /// subclasses. Apps should normally use [instance] or the factory constructor.
  DatabaseService.base();

  Database? _database;

  /// The database file name. Override in a subclass to change it.
  @protected
  String get dbName => 'npc_history.db';

  /// The database schema version. Override in a subclass to bump it.
  @protected
  int get dbVersion => 1;

  /// Lazily initializes and returns the database.
  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final path = join(documentsDirectory.path, dbName);
    return openDatabase(
      path,
      version: dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Activity/command history (like command_history in npcpy)
    await db.execute('''
      CREATE TABLE activity_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        timestamp TEXT NOT NULL,
        action TEXT NOT NULL,
        details TEXT,
        location TEXT
      )
    ''');

    // Conversation history (matches npcpy schema)
    await db.execute('''
      CREATE TABLE conversation_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        message_id TEXT UNIQUE NOT NULL,
        timestamp TEXT NOT NULL,
        role TEXT NOT NULL,
        content TEXT,
        conversation_id TEXT,
        directory_path TEXT,
        model TEXT,
        provider TEXT,
        npc TEXT,
        team TEXT,
        reasoning_content TEXT,
        tool_calls TEXT,
        tool_results TEXT,
        parent_message_id TEXT,
        device_id TEXT,
        device_name TEXT,
        params TEXT,
        input_tokens INTEGER,
        output_tokens INTEGER,
        cost TEXT
      )
    ''');

    // Core indexes
    await db.execute('CREATE INDEX idx_activity_timestamp ON activity_history(timestamp)');
    await db.execute('CREATE INDEX idx_activity_action ON activity_history(action)');
    await db.execute('CREATE INDEX idx_conversation_timestamp ON conversation_history(timestamp)');
    await db.execute('CREATE INDEX idx_conversation_id ON conversation_history(conversation_id)');

    // Let subclasses add their own tables
    await onCreateExtras(db, version);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    await onUpgradeExtras(db, oldVersion, newVersion);
  }

  /// Hook for subclasses to add tables when the database is first created.
  /// Runs inside the same transaction as the core schema creation.
  @protected
  Future<void> onCreateExtras(Database db, int version) async {
    // Default: no extra tables.
  }

  /// Hook for subclasses to handle database upgrades.
  @protected
  Future<void> onUpgradeExtras(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    // Default: no-op.
  }

  // ==================== Activity History ====================

  /// Record a generic activity in the history log.
  Future<int> addActivity(String action, String details, {String? location}) async {
    final db = await database;
    return db.insert('activity_history', {
      'timestamp': DateTime.now().toIso8601String(),
      'action': action,
      'details': details,
      'location': location,
    });
  }

  /// Return recent activity entries, newest first.
  Future<List<Map<String, dynamic>>> getActivityHistory({int limit = 100, int offset = 0}) async {
    final db = await database;
    return db.query(
      'activity_history',
      orderBy: 'timestamp DESC',
      limit: limit,
      offset: offset,
    );
  }

  /// Search activity history by action or details.
  Future<List<Map<String, dynamic>>> searchActivity(String searchTerm) async {
    final db = await database;
    return db.query(
      'activity_history',
      where: 'LOWER(action) LIKE LOWER(?) OR LOWER(details) LIKE LOWER(?)',
      whereArgs: ['%$searchTerm%', '%$searchTerm%'],
      orderBy: 'timestamp DESC',
      limit: 50,
    );
  }

  /// Filter activity history by action and optional time window.
  Future<List<Map<String, dynamic>>> getActivityByAction(
    String action, {
    int? hours,
    int? days,
  }) async {
    final db = await database;
    var whereClause = 'action = ?';
    final whereArgs = <dynamic>[action];

    if (hours != null) {
      final since = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
      whereClause += ' AND timestamp > ?';
      whereArgs.add(since);
    } else if (days != null) {
      final since = DateTime.now().subtract(Duration(days: days)).toIso8601String();
      whereClause += ' AND timestamp > ?';
      whereArgs.add(since);
    }

    return db.query(
      'activity_history',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'timestamp DESC',
    );
  }

  /// Count how many times an app has been launched in a given window.
  Future<int> countAppLaunches(String appName, {int? hours, int? days}) async {
    final db = await database;
    var whereClause = "action = 'App Launch' AND details = ?";
    final whereArgs = <dynamic>[appName];

    if (hours != null) {
      final since = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
      whereClause += ' AND timestamp > ?';
      whereArgs.add(since);
    } else if (days != null) {
      final since = DateTime.now().subtract(Duration(days: days)).toIso8601String();
      whereClause += ' AND timestamp > ?';
      whereArgs.add(since);
    }

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM activity_history WHERE $whereClause',
      whereArgs,
    );
    return (result.first['count'] as int?) ?? 0;
  }

  // ==================== Conversation History ====================

  /// Generate a unique message id.
  String generateMessageId() {
    return 'msg_${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Generate a unique conversation id.
  String generateConversationId() {
    return 'conv_${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Store a message in the conversation history.
  Future<int> addConversation({
    required String role,
    required String content,
    String? conversationId,
    String? directoryPath,
    String? model,
    String? provider,
    String? npc,
    String? team,
    String? reasoningContent,
    String? toolCalls,
    String? toolResults,
    String? parentMessageId,
    String? deviceId,
    String? deviceName,
    int? inputTokens,
    int? outputTokens,
    String? cost,
  }) async {
    final db = await database;
    return db.insert('conversation_history', {
      'message_id': generateMessageId(),
      'timestamp': DateTime.now().toIso8601String(),
      'role': role,
      'content': content,
      'conversation_id': conversationId,
      'directory_path': directoryPath,
      'model': model,
      'provider': provider,
      'npc': npc,
      'team': team,
      'reasoning_content': reasoningContent,
      'tool_calls': toolCalls,
      'tool_results': toolResults,
      'parent_message_id': parentMessageId,
      'device_id': deviceId,
      'device_name': deviceName,
      'input_tokens': inputTokens,
      'output_tokens': outputTokens,
      'cost': cost,
    });
  }

  /// Return messages for a conversation, or the most recent messages overall.
  Future<List<Map<String, dynamic>>> getConversationHistory({
    String? conversationId,
    int limit = 100,
  }) async {
    final db = await database;
    if (conversationId != null) {
      return db.query(
        'conversation_history',
        where: 'conversation_id = ?',
        whereArgs: [conversationId],
        orderBy: 'timestamp ASC',
        limit: limit,
      );
    }
    return db.query(
      'conversation_history',
      orderBy: 'timestamp DESC',
      limit: limit,
    );
  }

  /// Return distinct recent conversation summaries.
  Future<List<Map<String, dynamic>>> getRecentConversations({int limit = 50}) async {
    final db = await database;
    return db.rawQuery('''
      SELECT conversation_id, MAX(timestamp) as last_message, COUNT(*) as message_count
      FROM conversation_history
      WHERE conversation_id IS NOT NULL
      GROUP BY conversation_id
      ORDER BY last_message DESC
      LIMIT ?
    ''', [limit]);
  }

  /// Delete all messages belonging to a conversation.
  Future<void> clearConversation(String conversationId) async {
    final db = await database;
    await db.delete(
      'conversation_history',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
    );
  }

  // ==================== Utility ====================

  /// Close the database connection. It will be reopened on next access.
  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }

  /// Delete all data from the core tables.
  Future<void> deleteAllData() async {
    final db = await database;
    await db.delete('activity_history');
    await db.delete('conversation_history');
  }

  /// Return row counts for the core tables.
  Future<Map<String, int>> getStats() async {
    final db = await database;
    final activityCount = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM activity_history'),
    ) ?? 0;
    final conversationCount = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM conversation_history'),
    ) ?? 0;

    return {
      'activity_count': activityCount,
      'conversation_count': conversationCount,
    };
  }
}
