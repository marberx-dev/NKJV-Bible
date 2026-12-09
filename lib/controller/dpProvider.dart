import 'dart:convert';
import 'dart:io' as io;
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html_unescape/html_unescape.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as sqlcipher;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:biblebookapp/Model/dailyVersesMainListModel.dart';
import 'package:biblebookapp/view/constants/assets_constants.dart';
import 'package:biblebookapp/view/screens/calendar_screen/model/calendar_model.dart';

import '../Model/bookMarkModel.dart';
import '../Model/highLightContentModal.dart';
import '../Model/saveImagesModel.dart';
import '../Model/saveNotesModel.dart';
import '../Model/verseBookContentModel.dart';

/// Single source of truth: same file + directory as [DBHelper.initDatabase].
/// Prevents "latest → latest" opening a different path than migration code.
class BibleEncryptedDbPaths {
  static const String fileName = 'bible_enc.db';

  static Future<String> absolutePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, fileName);
  }
}

class DBHelper {
  // Can be opened either as encrypted (sqlcipher) or as plain sqlite depending
  // on what exists on disk and whether password/encryption format matches.
  // Keep dynamic so we can still query in fallback scenarios.
  static dynamic _db;

  /// Verse highlight/bookmark/note flags changed. Reading reloads on return.
  static bool readingVerseFlagsDirty = false;

  /// Cold start (Splash): drop any in-memory connection so we always open
  /// the on-disk `bible_enc.db`. Fixes stale singleton after reinstall/overwrite
  /// when prefs were restored but the DB file is new or empty.
  static Future<void> resetStaticDatabaseConnection() async {
    if (_db != null) {
      try {
        await _db!.close();
      } catch (_) {}
      _db = null;
    }
  }

  Future<dynamic> get db async {
    if (_db != null && _db.isOpen == true) {
        return _db;
      }
        _db = await initDatabase();
        return _db;
  }

  /// Same as [db] — useful for diagnostics snippets.
  Future<dynamic> get database async => db;

  /// Debug: Check what DB files exist on disk
  static Future<void> debugPrintDatabaseFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final files = [
        'bible.db',
        '.bible.db',
        'bible2.db',
        BibleEncryptedDbPaths.fileName,
      ];
      
      print('DB_FILES_CHECK: Checking database files in ${dir.path}');
      for (final filename in files) {
        final file = File(p.join(dir.path, filename));
        final exists = await file.exists();
        final size = exists ? await file.length() : 0;
        print('DB_FILES_CHECK: $filename exists=$exists size=${size}bytes');
      }
    } catch (e) {
      print('DB_FILES_CHECK error: $e');
    }
  }

  /// Debug: log My Library row counts + encrypted DB path (filter logs: `LIBRARY_COUNTS`).
  static Future<void> debugPrintLibraryTableCounts() async {
    try {
      final db = await DBHelper().db;
      if (db == null) {
        print('LIBRARY_COUNTS DB is null');
        return;
      }
      final bookmark = await db.rawQuery("SELECT COUNT(*) as c FROM bookmark");
      final highlight =
          await db.rawQuery("SELECT COUNT(*) as c FROM highlight");
      final underline =
          await db.rawQuery("SELECT COUNT(*) as c FROM underline");
      final notes = await db.rawQuery("SELECT COUNT(*) as c FROM save_notes");
      print('LIBRARY_COUNTS BOOKMARK: ${bookmark.first['c']}');
      print('LIBRARY_COUNTS HIGHLIGHT: ${highlight.first['c']}');
      print('LIBRARY_COUNTS UNDERLINE: ${underline.first['c']}');
      print('LIBRARY_COUNTS NOTES: ${notes.first['c']}');
      print('LIBRARY_COUNTS DB PATH: ${db.path}');
      
      // Additional diagnostic: check if tables exist and show sample data
      try {
        final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
        print('LIBRARY_COUNTS TABLES: ${tables.map((t) => t['name']).join(', ')}');
        
        if (bookmark.first['c'] as int > 0) {
          final sample = await db.rawQuery("SELECT id, book_num, chapter_num, verse_num FROM bookmark LIMIT 3");
          print('LIBRARY_COUNTS BOOKMARK_SAMPLE: $sample');
        }
      } catch (e) {
        print('LIBRARY_COUNTS table check error: $e');
      }
    } catch (e, st) {
      print('LIBRARY_COUNTS error: $e\n$st');
    }
  }

  initDatabase() async {
    final String path = await BibleEncryptedDbPaths.absolutePath();
    final password = dotenv.env[AssetsConstants.dbPasswordKey];

    Future<void> onUpgrade(dynamic db, int oldVersion, int newVersion) async {
      if (oldVersion < 2) {
        await db.execute(
            'CREATE TABLE "calendar" (id INTEGER PRIMARY KEY AUTOINCREMENT,"title" TEXT,"date"	DATETIME)');
      }
      if (oldVersion < 3) {
        await db.execute(
            'CREATE TABLE IF NOT EXISTS "dailyVersesnew" (id INTEGER PRIMARY KEY AUTOINCREMENT, "Category_Name" TEXT, "Category_Id" INTEGER, "Book" TEXT, "Book_Id" INTEGER, "Chapter" INTEGER, "Verse" TEXT, "Date" TEXT, "Verse_Num" INTEGER)');

        try {
          await db.execute('ALTER TABLE bookmark ADD COLUMN plaincontent VARCHAR');
        } catch (e) {
          debugPrint('bookmark: plaincontent already exists or error: $e');
        }
        try {
          await db.execute('ALTER TABLE save_notes ADD COLUMN plaincontent VARCHAR');
        } catch (e) {
          debugPrint('save_notes: plaincontent already exists or error: $e');
        }
        try {
          await db.execute('ALTER TABLE highlight ADD COLUMN plain_content VARCHAR');
        } catch (e) {
          debugPrint('highlight: plain_content already exists or error: $e');
        }
        try {
          await db.execute('ALTER TABLE highlight ADD COLUMN verse_id VARCHAR');
        } catch (e) {
          debugPrint('highlight: verse_id already exists or error: $e');
        }
      }
    }

    debugPrint(
        'DBHelper.initDatabase opening: $path encryptedPasswordPresent=${password != null && password.isNotEmpty}');

    // 1) Preferred path: open as encrypted SQLCipher.
    if (password != null && password.isNotEmpty) {
      try {
        return await sqlcipher.openDatabase(
          path,
        version: 3,
        password: password,
          onCreate: _onCreate,
          onUpgrade: onUpgrade,
        );
      } catch (e) {
        debugPrint('DBHelper.initDatabase encrypted open failed: $e');
      }
    }

    // 2) Fallback: open as plain sqlite. Fixes situations where the file
    // on disk isn't actually encrypted (or password/encryption format mismatch).
    return await plain.openDatabase(
            path,
            version: 3,
      onCreate: _onCreate,
            onUpgrade: onUpgrade,
    );
  }

  _onCreate(dynamic db, int version) async {
    try {
      await db.execute(
          'CREATE TABLE "calendar" (id INTEGER PRIMARY KEY AUTOINCREMENT,"title" TEXT,"date"	DATETIME)');
      await db.execute(
          'CREATE TABLE "verse" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num"	INTEGER, "chapter_num"	INTEGER, "verse_num"	INTEGER,"content"	TEXT,"is_read"	TEXT,"is_bookmarked"	TEXT,"is_underlined"	TEXT,"is_highlighted"	TEXT,"is_noted"	TEXT)');
      await db.execute(
          'CREATE TABLE "bookmark" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR, "plaincontent" VARCHAR,"bookName" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "save_notes" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR,"book_name" VARCHAR, "notes" VARCHAR, "plaincontent" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "highlight" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR, "plain_content" VARCHAR, verse_id VARCHAR, "book_name" VARCHAR,"color" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "underline" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR, "plaincontent" VARCHAR, "bookName" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "book" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num"	INTEGER,"title"	TEXT,"short_title"	TEXT,"chapter_count"	INTEGER,"read_per"	TEXT)');
      await db.execute(
          'CREATE TABLE "save_images" (id INTEGER PRIMARY KEY AUTOINCREMENT,"image_path"	TEXT)');
      await db.execute(
          'CREATE TABLE "dailyVersesMainList" (id INTEGER PRIMARY KEY AUTOINCREMENT,"Category_Name" TEXT,"Category_Id" INTEGER,"Book" TEXT,"Book_Id" INTEGER,"Chapter" INTEGER, "Verse" TEXT)');
      await db.execute(
          'CREATE TABLE "dailyVerses" (id INTEGER PRIMARY KEY AUTOINCREMENT,"Category_Name" TEXT,"Category_Id" INTEGER,"Book" TEXT,"Book_Id" INTEGER,"Chapter" INTEGER, "Verse" TEXT,"Date" TEXT,"Verse_Num" INTEGER )');
      await db.execute(
          'CREATE TABLE "dailyVersesnew" (id INTEGER PRIMARY KEY AUTOINCREMENT,"Category_Name" TEXT,"Category_Id" INTEGER,"Book" TEXT,"Book_Id" INTEGER,"Chapter" INTEGER, "Verse" TEXT,"Date" TEXT,"Verse_Num" INTEGER )');
    } catch (e) {
      debugPrint('Error Creating Tables: $e');
    }
  }

////
  /// Calendar CRUD
  ///
////
  Future<void> saveCalendarData(CalendarModel calendar) async {
    var dbAccount = await db;
    try {
      await dbAccount!.insert("calendar", calendar.toJson());
    } catch (_) {
      rethrow;
    }
  }

  Future<List<CalendarModel>> getCalendarData() async {
    try {
      var dbAccount = await db;
      final List<Map<String, Object?>> queryResult =
          await dbAccount!.query("calendar");
      return queryResult.map((e) => CalendarModel.fromJson(e)).toList();
    } catch (_) {
      rethrow;
    }
  }

  /// Older builds re-inserted every calendar row on each launch. Keep the
  /// oldest copy of each title + date and drop the rest. Never throws.
  Future<int> removeDuplicateCalendarRows() async {
    try {
      final dbAccount = await db;
      if (dbAccount == null) return 0;
      final int removed = await dbAccount.rawDelete(
        'DELETE FROM calendar WHERE id NOT IN '
        '(SELECT MIN(id) FROM calendar GROUP BY title, date)',
      );
      if (removed > 0) {
        debugPrint('removeDuplicateCalendarRows: removed $removed rows');
      }
      return removed;
    } catch (e) {
      debugPrint('removeDuplicateCalendarRows error: $e');
      return 0;
    }
  }

  Future<int> deleteCalendarData(int id) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("calendar", where: "id = ?", whereArgs: [id]);
  }

  Future<int> updateCalendarData(CalendarModel calendarData) async {
    var dbClient = await db;
    var res = await dbClient!.update("calendar", calendarData.toJson(),
        where: "id = ?", whereArgs: [calendarData.id]);
    return res;
  }

  ////
  /// End of Calendar CRUD
  ///
  ///.

  /// Save images
  Future<SaveImageModel> saveImage(SaveImageModel saveimagemodel) async {
    var dbAccount = await db;
    try {
      await dbAccount!.insert("save_images", saveimagemodel.toJson());
    } catch (e) {
      // print(e);
    }
    return saveimagemodel;
  }

  ///
  ///
  ///
  Future<List<SaveImageModel>> getImage() async {
    try {
      var dbAccount = await db;
      final List<Map<String, Object?>> queryResult =
          await dbAccount!.query("save_images", orderBy: "id DESC");
      return queryResult.map((e) => SaveImageModel.fromJson(e)).toList();
    } catch (_) {
      rethrow;
    }
  }

  Future<int> deleteImage(int id) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("save_images", where: "id = ?", whereArgs: [id]);
  }

  /// main Book List content

  Future<int> updateBookData(int id, String title, String value) async {
    var dbClient = await db;
    var res = await dbClient!
        .update("book", {title: value}, where: "id = ?", whereArgs: [id]);
    return res;
  }

  /// verse Book content
  Future<List<VerseBookContentModel>> getVerse() async {
    var dbAccount = await db;
    final List<Map<String, Object?>> queryResult =
        await dbAccount!.query("verse");
    debugPrint("queryResult V is  $queryResult");
    return queryResult.map((e) => VerseBookContentModel.fromJson(e)).toList();
  }

  /// Paint one verse flag from a library row.
  /// Library stores the on-screen chapter and verse (1-based). The verse table
  /// stores verse_num 0-based, and chapter_num may be 0-based too.
  /// When [plainText] is set, only a row with that same text is marked.
  Future<int> updateVerseFlagByLibraryPlace({
    required num? bookNum,
    required num? chapterNum,
    required num? verseNum,
    required String column,
    required String value,
    String plainText = '',
  }) async {
    const allowed = {
      'is_bookmarked',
      'is_highlighted',
      'is_underlined',
      'is_noted',
    };
    if (!allowed.contains(column)) return 0;
    final book = bookNum?.toInt();
    final chapter = chapterNum?.toInt();
    final verse = verseNum?.toInt();
    if (book == null || chapter == null || verse == null) return 0;
    if (book < 0 || chapter < 0 || verse < 0) return 0;
    final wanted = plainText.trim();
    if (book == 0 && wanted.isEmpty) return 0;

    final dbClient = await db;
    if (dbClient == null) return 0;

    final books = <int>[book, if (book > 0) book - 1];
    final chapters = <int>[if (chapter > 0) chapter - 1, chapter];
    final verses = <int>[if (verse > 0) verse - 1, verse];

    for (final b in books) {
      for (final c in chapters) {
        for (final v in verses) {
          final rows = await dbClient.query(
            'verse',
            columns: ['id', 'content'],
            where: 'book_num = ? AND chapter_num = ? AND verse_num = ?',
            whereArgs: [b, c, v],
            limit: 1,
          );
          if (rows.isEmpty) continue;
          if (wanted.isNotEmpty) {
            final htmlContent = rows.first['content']?.toString() ?? '';
            final parsed =
                html_parser.parse(htmlContent).body?.text?.trim() ?? '';
            if (parsed != wanted) continue;
          }
          final id = rows.first['id'];
          final res = await dbClient.update(
            'verse',
            {column: value},
            where: 'id = ?',
            whereArgs: [id],
          );
          if (res > 0) {
            readingVerseFlagsDirty = true;
            return res;
          }
        }
      }
    }

    return 0;
  }

  Future<int> updateVersesData(int? id, String title, String value) async {
    if (id != null) {
      var dbClient = await db;
      var res = await dbClient!
          .update("verse", {title: value}, where: "id = ?", whereArgs: [id]);
      readingVerseFlagsDirty = true;
      return res;
    }
    return 0;
  }

  Future<int> updateVersesDataBatch(
      int id, Map<String, dynamic> updates) async {
    var dbClient = await db;
    var res = await dbClient!.update(
      "verse",
      updates,
      where: "id = ?",
      whereArgs: [id],
    );
    readingVerseFlagsDirty = true;
    return res;
  }

  Future<int> updateVersesDataByContent(
      String content, String title, String value) async {
    var dbClient = await db;
    var res = await dbClient!.update("verse", {title: value},
        where: "content = ?", whereArgs: [content]);
    readingVerseFlagsDirty = true;
    return res;
  }

  Future<int> updateVersesDataByContentnew(
      String plainContent, String title, String value) async {
    final dbClient = await db;

    // Step 1: Get all verses
    final List<Map<String, dynamic>> verses = await dbClient!.query("verse");

    // Step 2: Find the one with matching plain text
    for (final verse in verses) {
      final htmlContent = verse["content"] ?? "";
      final parsedText = html_parser.parse(htmlContent).body?.text ?? "";
      // debugPrint(
      //     "check highlight - ${verse["id"]}  ${parsedText.trim()} =  ${plainContent.trim()}");
      if (parsedText.trim() == plainContent.trim()) {
        final int id = verse["id"];

        // Step 3: Update this verse
        readingVerseFlagsDirty = true;
        return await dbClient.update(
          "verse",
          {title: value},
          where: "id = ?",
          whereArgs: [id],
        );
      }
    }

    return 0; // No match found
  }

  Future<int> updateVersesDataByContentnewcheck(
      String plainContent, String title, String value, {int? bookNum}) async {
    final dbClient = await db;

    // Step 1: Get all verses
    final List<Map<String, dynamic>> verses = await dbClient!.query("verse");
    final bookNums = bookNum == null
        ? null
        : <int>{bookNum, if (bookNum > 0) bookNum - 1};

    // Step 2: Find the one with matching plain text
    for (final verse in verses) {
      if (bookNums != null) {
        final rowBook = int.tryParse('${verse["book_num"]}');
        if (rowBook == null || !bookNums.contains(rowBook)) continue;
      }
      final htmlContent = verse["content"] ?? "";
      final parsedText = html_parser.parse(htmlContent).body?.text ?? "";

      if (parsedText.trim() == plainContent.trim()) {
        final int id = verse["id"];
        // debugPrint(
        //     "check highlight - ${verse["id"]}  ${parsedText.trim()} =  ${plainContent.trim()}");
        // Step 3: Update this verse
        readingVerseFlagsDirty = true;
        return await dbClient.update(
          "verse",
          {title: value},
          where: "id = ?",
          whereArgs: [id],
        );
      }
    }

    return 0; // No match found
  }

  Future<int> updateVersesDataByContentmy(
      String content, String title, String value) async {
    // var dbClient = await db;
    // var res = await dbClient!.update("verse", {title: value},
    //     where: "content = ?", whereArgs: [content]);
    // return res;
    final dbClient = await db;
    try {
      final res = await dbClient!.update(
        'verse',
        {title: value},
        where: 'content = ?',
        whereArgs: [content],
      );
      readingVerseFlagsDirty = true;
      return res;
    } catch (e) {
      debugPrint('Error updating verse: $e');
      return 0; // or -1 based on how you handle failure
    }
  }

  ///BookMark Functions
  Future<BookMarkModel> insertBookmark(BookMarkModel bookmarkmodel) async {
    var dbAccount = await db;
    try {
      await dbAccount!.insert("bookmark", bookmarkmodel.toJson());
    } catch (e) {
      // print(e);
    }
    return bookmarkmodel;
  }

  ///
  ///
  ///
  Future<List<BookMarkModel>> getBookMark() async {
    var dbAccount = await db;
    final List<Map<String, Object?>> queryResult =
        await dbAccount!.query("bookmark", orderBy: "id DESC");
    return queryResult.map((e) => BookMarkModel.fromJson(e)).toList();
  }

  Future<int> deleteBookmark(int id) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("bookmark", where: "id = ?", whereArgs: [id]);
  }

  Future<int> deleteBookmarkByContent(String content) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("bookmark", where: "content = ?", whereArgs: [content]);
  }

  Future clearBookMarkTable() async {
    var dbAccount = await db;
    try {
      await dbAccount!.delete("bookmark");
    } catch (e) {
      // print(e);
    }
  }

  /// Save Notes Functions
  Future<SaveNotesModel> insertNotes(SaveNotesModel savenotesmodel) async {
    var dbAccount = await db;
    try {
      await dbAccount!.insert("save_notes", savenotesmodel.toJson());
    } catch (e) {
      // print(e);
    }
    return savenotesmodel;
  }

  ///
  ///
  ///
  Future<List<SaveNotesModel>> getNotes() async {
    var dbAccount = await db;
    final List<Map<String, Object?>> queryResult =
        await dbAccount!.query("save_notes", orderBy: "id DESC");
    // print(queryResult);
    return queryResult.map((e) => SaveNotesModel.fromJson(e)).toList();
  }

  Future<int> updateNotesData(
      String content, String title, String value) async {
    var dbClient = await db;
    var res = await dbClient!.update("save_notes", {title: value},
        where: "content = ?", whereArgs: [content]);
    return res;
  }

  Future<int> deleteNotes(int id) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("save_notes", where: "id = ?", whereArgs: [id]);
  }

  Future<int> deleteNotesByContent(String content) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("save_notes", where: "content = ?", whereArgs: [content]);
  }

  Future clearNotesTable() async {
    var dbAccount = await db;
    try {
      await dbAccount!.delete("save_notes");
    } catch (e) {
      // print(e);
    }
  }

  ///Highlight Functions

  Future<HighLightContentModal> insertIntoHighLight(
      HighLightContentModal highlightcontentmodel) async {
    var dbAccount = await db;
    try {
      await dbAccount!.insert("highlight", highlightcontentmodel.toJson());
    } catch (e) {
      // print(e);
    }
    return highlightcontentmodel;
  }

  ///
  ///
  ///
  Future<List<HighLightContentModal>> getHighlight() async {
    var dbAccount = await db;
    final List<Map<String, Object?>> queryResult =
        await dbAccount!.query("highlight", orderBy: "id DESC");
    // print(queryResult);
    return queryResult.map((e) => HighLightContentModal.fromJson(e)).toList();
  }

  Future<String?> getColorByContent(String content) async {
    var dbAccount = await db;
    // final List<Map<String, Object?>> queryResult = await dbAccount!.query(
    //   //   "highlight",
    //   //   where: "content = ?",
    //   //   whereArgs: [content],
    //   //  columns: ["color"],
    //   "highlight",
    //   where: "content = ?",
    //   whereArgs: [content],
    //   limit: 1, // We only need the first match
    // );

    final normalized = normalizeHtml(content);

    // debugPrint("highlight colr parse 2 : $normalized");

    final result = await dbAccount!.query(
      "highlight",
      where: "LOWER(plain_content) = LOWER(?)",
      whereArgs: [normalized],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return result.first["color"]?.toString();
    }

    return null;

    // if (queryResult.isNotEmpty) {

    // return queryResult.first["color"] as String?;
    // }
    //  return null;
  }

  String normalizeHtml(String htmlContent) {
    final unescape = HtmlUnescape();
    final document = html_parser.parse(htmlContent);
    final normalized =
        unescape.convert(document.body?.text ?? htmlContent).trim();
    return normalized.replaceAll("'", '').replaceAll('"', '');
    // return unescape.convert(document.body?.text ?? htmlContent).trim();
    //return document.body?.text.trim() ?? htmlContent.trim();
  }

  // Stream<String?> getColorStreamByContent(String content) {
  //   return Stream.fromFuture(getColorByContent(content));
  // }

  Stream<String?> getColorStreamByContent(String content) async* {
    final color = await getColorByContent(content);
    yield color;
  }

  Future<int> deleteHighlight(int id) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("highlight", where: "id = ?", whereArgs: [id]);
  }

  Future<int> deleteHighlightByContent(String content) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("highlight", where: "content = ?", whereArgs: [content]);
  }

  Future<int> updateHighLight(
      HighLightContentModal highlight, content, data) async {
    var dbAccount = await db;
    return await dbAccount!.update("highlight", highlight.toJson(),
        where: '$content = ?', whereArgs: [data]);
  }

  Future clearHighLightTable() async {
    var dbAccount = await db;
    try {
      await dbAccount!.delete("highlight");
    } catch (e) {
      // print(e);
    }
  }

  ///UnderLine Functions
  Future<BookMarkModel> insertUnderLine(BookMarkModel bookmarkmodel) async {
    var dbAccount = await db;
    try {
      await dbAccount!.insert("underline", bookmarkmodel.toJson());
    } catch (e) {
      // print(e);
    }
    return bookmarkmodel;
  }

  ///
  ///
  ///
  Future<List<BookMarkModel>> getUnderLine() async {
    var dbAccount = await db;
    final List<Map<String, Object?>> queryResult =
        await dbAccount!.query("underline", orderBy: "id DESC");
    print(queryResult);
    return queryResult.map((e) => BookMarkModel.fromJson(e)).toList();
  }

  Future<int> deleteUnderline(int id) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("underline", where: "id = ?", whereArgs: [id]);
  }

  Future<int> deleteUnderlineByContent(String content) async {
    var dbAccount = await db;
    return await dbAccount!
        .delete("underline", where: "content = ?", whereArgs: [content]);
  }

  Future clearUnderLine() async {
    var dbAccount = await db;
    try {
      await dbAccount!.delete("underline");
    } catch (e) {
      // print(e);
    }
  }

  Future<List<VerseBookContentModel>> getSelectedBookContent(
      selectedBookNum, selectedChapter) async {
    var dbAccount = await db;
    final List<Map<String, Object?>> queryResult = await dbAccount!.rawQuery(
        "SELECT * From verse WHERE book_num ='${int.parse(selectedBookNum)}' AND chapter_num = '${int.parse(selectedChapter) - 1}'");
    return queryResult.map((e) => VerseBookContentModel.fromJson(e)).toList();
  }
}

// class DBMigrationHelper {
//   static const _unencryptedDbName = 'bible.db';
//   static const _encryptedDbName = '.bible.db';
//   static const _newDbName = 'bible_enc.db'; // ✅ Target encrypted DB

//   static Future<String?> getSourceDbPath() async {
//     final dir = await getApplicationDocumentsDirectory();
//     final unencryptedPath = p.join(dir.path, _unencryptedDbName);
//     final encryptedPath = p.join(dir.path, _encryptedDbName);

//     if (await File(unencryptedPath).exists()) {
//       debugPrint("testapp Found unencrypted DB at: $unencryptedPath");
//       return unencryptedPath;
//     } else if (await File(encryptedPath).exists()) {
//       debugPrint("testapp Found encrypted DB at: $encryptedPath");
//       return encryptedPath;
//     }
//     return null;
//   }

//   static Future<String> getNewDbPath() async {
//     final dir = await getApplicationDocumentsDirectory();
//     return p.join(dir.path, _newDbName);
//   }

//   static Future<void> migrateToEncryptedDatabase(String password) async {
//     final sourceDbPath = await getSourceDbPath();
//     final newDbPath = await getNewDbPath();

//     if (await File(newDbPath).exists()) {
//       //debugPrint('testapp New encrypted DB already exists at $newDbPath');
//       return;
//     }

//     if (sourceDbPath == null || !await File(sourceDbPath).exists()) {
//       debugPrint('testapp No source DB found for migration.');
//       return;
//     }

//     // await EasyLoading.showInfo('Please wait... Updating database...');

//     final isUnencrypted = sourceDbPath.endsWith(_unencryptedDbName);

//     // // Step 1: Open source DB (plain or encrypted)
//     // final oldDb = isUnencrypted
//     //     ? await plain.openDatabase(sourceDbPath)
//     //     : await sqlcipher.openDatabase(sourceDbPath, password: password);

//     // // Step 2: Open new encrypted DB
//     // final newDb = await sqlcipher.openDatabase(
//     //   newDbPath,
//     //   password: password,
//     //   version: 3,
//     //   onCreate: (db, version) async {
//     //     await _createTables(db); // replicate schema
//     //   },
//     // );

//     // // Step 3: Copy tables and data
//     // final tables = await oldDb.rawQuery(
//     //     "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'");

//     // for (final tableMap in tables) {
//     //   final tableName = tableMap['name'] as String;
//     //   final rows = await oldDb.query(tableName);
//     //   for (final row in rows) {
//     //     try {
//     //       await newDb.insert(tableName, row);
//     //     } catch (e) {
//     //       debugPrint("testapp Error inserting into $tableName: $e");
//     //     }
//     //   }
//     // }

//     // Step 1: Open source DB (plain or encrypted)
//     late Database oldDb;
//     try {
//       oldDb = isUnencrypted
//           ? await plain.openDatabase(sourceDbPath)
//           : await sqlcipher.openDatabase(sourceDbPath, password: password);
//     } catch (e) {
//       debugPrint('Error opening source DB: $e');
//       return;
//     }

//     // Step 2: Create & open encrypted target DB
//     late Database newDb;
//     try {
//       newDb = await sqlcipher.openDatabase(
//         newDbPath,
//         password: password,
//         version: 3,
//         onCreate: (db, version) async {
//           await _createTables(db); // Ensure schema
//         },
//       );
//     } catch (e) {
//       debugPrint('Error creating encrypted DB: $e');
//       return;
//     }

//     // Step 3: Copy all tables
//     try {
//       final tables = await oldDb.rawQuery(
//           "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'");

//       for (final tableMap in tables) {
//         final tableName = tableMap['name'] as String;
//         final rows = await oldDb.query(tableName);
//         for (final row in rows) {
//           try {
//             await newDb.insert(tableName, row);
//           } catch (e) {
//             debugPrint("Insert error in '$tableName': $e");
//           }
//         }
//       }
//     } catch (e) {
//       debugPrint('Error during table migration: $e');
//     }

//     try {
//       final String dailyVerseResponse =
//           await rootBundle.loadString('assets/jsonFile/dailyVerse.json');
//       final dailyVerseData = json.decode(dailyVerseResponse);

//       final dailyVerseDataList = List.from(dailyVerseData)
//           .map<DailyVersesMainListModel>(
//               (item) => DailyVersesMainListModel.fromJson(item))
//           .toList();

//       await newDb.transaction((txn) async {
//         await txn.delete('dailyVersesMainList');
//         final batch = txn.batch();

//         for (final item in dailyVerseDataList) {
//           final insertData = {
//             "Category_Name": item.mainCategory,
//             "Category_Id": item.categoryId,
//             "Book": item.book,
//             "Book_Id": item.bookId,
//             "Chapter": item.chapter,
//             "Verse": item.verse,
//           };
//           batch.insert('dailyVersesMainList', insertData);
//         }

//         final isUpload = await batch.commit();

//         if (isUpload.isNotEmpty) {
//           debugPrint("testapp dailyVersesMainList inserted successfully.");
//         }
//       });
//     } catch (e) {
//       debugPrint("testapp Error loading daily verses JSON: $e");
//     }

//     await oldDb.close();
//     await newDb.close();
//     // await EasyLoading.dismiss();

//     // try {
//     //   final dir = await getApplicationDocumentsDirectory();
//     //   final oldDbFile = File(p.join(dir.path, 'bible.db'));
//     //   if (await oldDbFile.exists()) {
//     //     await oldDbFile.delete();
//     //     debugPrint('Deleted old unencrypted DB: bible.db');
//     //   }

//     //   final dotDbFile = File(p.join(dir.path, '.bible.db'));
//     //   if (await dotDbFile.exists()) {
//     //     await dotDbFile.delete();
//     //     debugPrint('Deleted old encrypted DB: .bible.db');
//     //   }
//     // } catch (e) {
//     //   debugPrint('Error deleting old DB files: $e');
//     // }

//     debugPrint("testapp Migration to $newDbPath complete.");
//   }

class DBMigrationHelper {
  static const _unencryptedDbName = 'bible.db';
  static const _legacyEncryptedName = '.bible.db';
  static const _encryptedDbName = 'bible2.db';

  /// Per-table map: old column name -> new column name.
  /// bookmark uses plaincontent; highlight uses plain_content.
  static final Map<String, Map<String, String>> _columnMapForTable = {
    'bookmark': {
      'plain_content': 'plaincontent',
      'book_name': 'bookName',
    },
    'highlight': {
      'plaincontent': 'plain_content',
      'bookName': 'book_name',
      'verseid': 'verse_id',
    },
    'underline': {
      'plain_content': 'plaincontent',
      'book_name': 'bookName',
    },
    'save_notes': {
      'bookName': 'book_name',
      'plain_content': 'plaincontent',
    },
  };

  /// Rename legacy `.bible.db` → `bible2.db`
  static Future<void> _renameLegacyEncryptedIfAny() async {
    final dir = await getApplicationDocumentsDirectory();
    final legacyPath = p.join(dir.path, _legacyEncryptedName);
    final newNamePath = p.join(dir.path, _encryptedDbName);

    if (await File(legacyPath).exists()) {
      try {
        if (await File(newNamePath).exists()) {
          await File(legacyPath).delete();
          print(
              "copyUserDataFromLegacyIfNeeded: removed legacy $_legacyEncryptedName (target exists).");
        } else {
        await File(legacyPath).rename(newNamePath);
        print(
            "copyUserDataFromLegacyIfNeeded: renamed $_legacyEncryptedName → $_encryptedDbName");
        }
      } catch (e) {
        print("copyUserDataFromLegacyIfNeeded: rename error: $e");
      }
    }
  }

  static Future<bool> _isDatabaseEncrypted(String path) async {
    try {
      final db = await plain.openDatabase(path, singleInstance: false);
      await db.rawQuery("SELECT name FROM sqlite_master LIMIT 1");
      await db.close();
      debugPrint("testapp DB at $path is UNENCRYPTED.");
      return false;
    } catch (_) {
      debugPrint("testapp DB at $path is ENCRYPTED or not plain.");
      return true;
    }
  }

  static Future<String?> getSourceDbPath() async {
    await _renameLegacyEncryptedIfAny();

    final dir = await getApplicationDocumentsDirectory();
    final unencryptedPath = p.join(dir.path, _unencryptedDbName);
    final maybeEncryptedPath = p.join(dir.path, _encryptedDbName);

    if (await File(unencryptedPath).exists()) {
      print("copyUserDataFromLegacyIfNeeded: found plain DB at: $unencryptedPath");
      return unencryptedPath;
    }
    if (await File(maybeEncryptedPath).exists()) {
      print("copyUserDataFromLegacyIfNeeded: found DB at: $maybeEncryptedPath");
      return maybeEncryptedPath;
    }
    return null;
  }

  static Future<String> getNewDbPath() => BibleEncryptedDbPaths.absolutePath();

  static Future<bool> _targetDbHasCoreData(
      String targetPath, String password) async {
    try {
      final db = await sqlcipher.openDatabase(targetPath,
          password: password, singleInstance: false);
      final verseCountRows =
          await db.rawQuery("SELECT COUNT(*) as c FROM verse");
      final bookCountRows = await db.rawQuery("SELECT COUNT(*) as c FROM book");
      final verseCount = verseCountRows.isNotEmpty
          ? (verseCountRows.first["c"] as int?) ?? 0
          : 0;
      final bookCount = bookCountRows.isNotEmpty
          ? (bookCountRows.first["c"] as int?) ?? 0
          : 0;
      await db.close();
      return verseCount > 0 && bookCount > 0;
    } catch (e) {
      debugPrint("testapp Target DB core-data check failed: $e");
      return false;
    }
  }

  /// IMPORTANT: don't delete existing user data.
  /// Some users may already have bookmarks/highlights/notes even when
  /// verse/book tables are empty at migration time.
  static Future<bool> _targetDbHasLibraryData(
      String targetPath, String password) async {
    try {
      final db = await sqlcipher.openDatabase(targetPath,
          password: password, singleInstance: false);

      Future<int> countFrom(String table) async {
        try {
          final rows = await db.rawQuery("SELECT COUNT(*) as c FROM $table");
          return (rows.isNotEmpty ? (rows.first['c'] as int?) : null) ?? 0;
        } catch (_) {
          // Table may not exist in very old/corrupt DBs.
          return 0;
        }
      }

      final bookmarkCount = await countFrom('bookmark');
      final highlightCount = await countFrom('highlight');
      final underlineCount = await countFrom('underline');
      final notesCount = await countFrom('save_notes');

      await db.close();
      return bookmarkCount > 0 ||
          highlightCount > 0 ||
          underlineCount > 0 ||
          notesCount > 0;
    } catch (e) {
      debugPrint("testapp Target DB library-data check failed: $e");
      return false;
    }
  }

  /// Get columns from target table
  static Future<List<String>> _getTableColumns(
      sqlcipher.Database db, String table) async {
    final result = await db.rawQuery('PRAGMA table_info($table)');
    return result.map((row) => row['name'] as String).toList();
  }

  /// Filter + map old row to target schema (table-specific column names)
  static Map<String, Object?> _mapAndFilterRow(String tableName,
      Map<String, Object?> oldRow, List<String> targetColumns) {
    final tableMap = _columnMapForTable[tableName];
    final Map<String, Object?> mapped = {};
    oldRow.forEach((oldCol, value) {
      final newCol = (tableMap != null && tableMap.containsKey(oldCol))
          ? tableMap[oldCol]!
          : oldCol;
      if (targetColumns.contains(newCol)) {
        mapped[newCol] = value;
      }
    });
    return mapped;
  }

  static Future<void> migrateToEncryptedDatabase(String password) async {
    final sourceDbPath = await getSourceDbPath();
    final newDbPath = await getNewDbPath();

    if (await File(newDbPath).exists()) {
      // This file is the SAME path DBHelper opens (see BibleEncryptedDbPaths).
      final hasCore = await _targetDbHasCoreData(newDbPath, password);
      final hasLibrary = await _targetDbHasLibraryData(newDbPath, password);

      if (hasLibrary) {
        debugPrint(
            'testapp Target encrypted DB already has library data (core:${hasCore ? 1 : 0}, library:${hasLibrary ? 1 : 0}). Skipping migration.');
        return;
      }

      // ROOT CAUSE FIX: Never delete bible_enc.db while it still contains verse/book.
      // Old code logged "migrate user data only" but STILL ran delete → if no legacy
      // source remained, the file was gone and the next openDatabase created a NEW empty DB.
      if (hasCore) {
        debugPrint(
            'testapp Target encrypted DB has core data (verse/book). NOT deleting file — same DB app reads. Library copy runs via copyUserDataFromLegacyIfNeeded.');
        return;
      }

      // Open may have failed (wrong password) → both false; do not wipe a non-trivial file.
      final int fileSize = await File(newDbPath).length();
      const int minBytesToTreatAsRealDb = 4096;
      if (fileSize >= minBytesToTreatAsRealDb) {
        debugPrint(
            'testapp Target DB exists (${fileSize}b) but core/library probes empty — refusing delete (likely read/key issue, not empty DB).');
        return;
      }

      // Only rebuild from legacy when we can actually read a source file afterward.
      final bool sourceReady =
          sourceDbPath != null && await File(sourceDbPath).exists();
      if (!sourceReady) {
        debugPrint(
            'testapp Target looks empty but no legacy DB to rebuild from — NOT deleting bible_enc.db.');
        return;
      }

      try {
        final backupPath =
            '$newDbPath.bak.${DateTime.now().millisecondsSinceEpoch}';
        await File(newDbPath).copy(backupPath);
        debugPrint('testapp Backed up tiny/empty target DB to $backupPath');

        await File(newDbPath).delete();
        debugPrint(
            'testapp Removed tiny empty target DB; will migrate from legacy.');
      } catch (e) {
        debugPrint('testapp Failed to delete empty target DB: $e');
        return;
      }
    }
    if (sourceDbPath == null || !await File(sourceDbPath).exists()) {
      debugPrint('testapp No source DB found.');
      return;
    }

    final looksEncrypted = !sourceDbPath.endsWith(_unencryptedDbName)
        ? await _isDatabaseEncrypted(sourceDbPath)
        : false;

    // Open old DB
    dynamic oldDb;
    try {
      oldDb = looksEncrypted
          ? await sqlcipher.openDatabase(sourceDbPath,
              password: password, singleInstance: false)
          : await plain.openDatabase(sourceDbPath, singleInstance: false);
    } catch (e) {
      debugPrint('testapp Error opening source DB: $e');
      return;
    }

    // Create new encrypted DB
    sqlcipher.Database? newDb;
    try {
      newDb = await sqlcipher.openDatabase(
        newDbPath,
        password: password,
        singleInstance: false,
        version: 3,
        onCreate: (db, version) async {
          await _createTables(db);
        },
      );
    } catch (e) {
      debugPrint('testapp Error creating new DB: $e');
      await oldDb?.close();
      return;
    }

    /// Map legacy table names to current schema (so e.g. bookmarks -> bookmark).
    final Map<String, String> legacyTableToTarget = {
      'bookmarks': 'bookmark',
      'book_mark': 'bookmark',
      'bookMark': 'bookmark',
      'highlights': 'highlight',
      'high_light': 'highlight',
      'highLight': 'highlight',
      'underlines': 'underline',
      'under_line': 'underline',
      'underLine': 'underline',
      'notes': 'save_notes',
      'note': 'save_notes',
      'saved_notes': 'save_notes',
      'saveNotes': 'save_notes',
      'calender': 'calendar',
      'images': 'save_images',
      'saved_images': 'save_images',
      'saveImages': 'save_images',
      'daily_verses_main_list': 'dailyVersesMainList',
    };

    // Copy tables
    try {
      final tables = await oldDb.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );

      // Check if target already has core data to determine migration strategy
      final targetHasCore = await _targetDbHasCoreData(newDbPath, password);
      final userDataTables = ['bookmark', 'highlight', 'underline', 'save_notes', 'calendar', 'save_images', 'dailyVerses'];

      for (final tableMap in tables) {
        final legacyTableName = tableMap['name'] as String;
        if (legacyTableName == 'android_metadata') continue;

        final targetTableName =
            legacyTableToTarget[legacyTableName] ?? legacyTableName;

        // CRITICAL FIX: If target has core data, only migrate user data tables
        if (targetHasCore && !userDataTables.contains(targetTableName)) {
          debugPrint("testapp Migration: skipping core table '$targetTableName' (target already has core data)");
          continue;
        }

        List<String> targetColumns;
        try {
          targetColumns = await _getTableColumns(newDb, targetTableName);
        } catch (_) {
          debugPrint(
              "testapp Migration: no target table '$targetTableName', skip.");
          continue;
        }
        if (targetColumns.isEmpty) continue;

        final rows = await oldDb.query(legacyTableName);
        // One transaction per table: row-by-row autocommit took minutes for
        // the 31k-row legacy verse table.
        try {
          await newDb.transaction((txn) async {
            final batch = txn.batch();
        for (final row in rows) {
          final mappedRow =
              _mapAndFilterRow(targetTableName, row, targetColumns);
            if (mappedRow.isNotEmpty) {
                batch.insert(targetTableName, mappedRow,
                  conflictAlgorithm: sqlcipher.ConflictAlgorithm.ignore);
            }
            }
            await batch.commit(noResult: true, continueOnError: true);
          });
          } catch (e) {
            debugPrint("testapp Insert error in '$targetTableName': $e");
        }
        if (rows.isNotEmpty) {
          debugPrint(
              "testapp Migration: copied ${rows.length} rows $legacyTableName -> $targetTableName");
        }
      }

      try {
        final String dailyVerseResponse =
            await rootBundle.loadString('assets/jsonFile/dailyVerse.json');
        final dailyVerseData = json.decode(dailyVerseResponse) as List;
        final dailyVerseDataList = dailyVerseData
            .map<DailyVersesMainListModel>((item) =>
                DailyVersesMainListModel.fromJson(
                    Map<String, dynamic>.from(item as Map)))
            .toList();
        if (dailyVerseDataList.isEmpty) {
          debugPrint("testapp dailyVerse.json empty, keeping migrated data.");
        } else {
          await newDb.transaction((txn) async {
            await txn.delete('dailyVersesMainList');
            final batch = txn.batch();
            for (final item in dailyVerseDataList) {
              batch.insert('dailyVersesMainList', {
                "Category_Name": item.mainCategory ?? item.categoryName ?? '',
                "Category_Id": item.categoryId,
                "Book": item.book,
                "Book_Id": item.bookId,
                "Chapter": item.chapter,
                "Verse": item.verse?.toString() ?? '',
              });
            }
            await batch.commit();
            debugPrint("testapp dailyVersesMainList inserted successfully.");
          });
        }
      } catch (e) {
        debugPrint(
            "testapp Error loading daily verses JSON: $e (keeping migrated data)");
      }

      // CRITICAL: Verify migration was successful
      await _verifyMigrationSuccess(newDb, sourceDbPath!, password);
      debugPrint("testapp ✅ Migration finished successfully.");
    } catch (e) {
      debugPrint('testapp Migration error: $e');
    } finally {
      await oldDb?.close();
      await newDb.close();
    }
  }

  /// User-data and config tables to preserve on upgrade
  static const List<String> _userDataTables = [
    'bookmark',
    'highlight',
    'underline',
    'save_notes',
    'calendar',
    'save_images',
    'dailyVersesMainList',
  ];

  /// Verify that migration was successful by comparing data counts
  static Future<void> _verifyMigrationSuccess(
      sqlcipher.Database newDb, String sourceDbPath, String password) async {
    try {
      debugPrint("testapp Verifying migration success...");
      
      // Open source DB to compare counts
      final looksEncrypted = !sourceDbPath.endsWith('bible.db')
          ? await _isDatabaseEncrypted(sourceDbPath)
          : false;
      
      dynamic sourceDb = looksEncrypted
          ? await sqlcipher.openDatabase(sourceDbPath,
              password: password, singleInstance: false)
          : await plain.openDatabase(sourceDbPath, singleInstance: false);

      for (final tableName in _userDataTables) {
        try {
          // Get count from source
          int sourceCount = 0;
          try {
            final sourceRows = await sourceDb.rawQuery("SELECT COUNT(*) as c FROM $tableName");
            sourceCount = (sourceRows.isNotEmpty ? (sourceRows.first['c'] as int?) : 0) ?? 0;
          } catch (_) {
            // Table might not exist in source
            continue;
          }

          // Get count from target
          final targetRows = await newDb.rawQuery("SELECT COUNT(*) as c FROM $tableName");
          final targetCount = (targetRows.isNotEmpty ? (targetRows.first['c'] as int?) : 0) ?? 0;

          debugPrint("testapp Migration verification: $tableName source=$sourceCount target=$targetCount");
          
          if (sourceCount > 0 && targetCount == 0) {
            debugPrint("testapp ⚠️ WARNING: $tableName has $sourceCount rows in source but 0 in target!");
          }
        } catch (e) {
          debugPrint("testapp Migration verification error for $tableName: $e");
        }
      }
      
      await sourceDb?.close();
    } catch (e) {
      debugPrint("testapp Migration verification failed: $e");
    }
  }

  /// Call from Library screens when data is empty to retry copying from legacy DB.
  static Future<bool> tryRestoreLibraryDataFromLegacy() async {
    final password = dotenv.env[AssetsConstants.dbPasswordKey];
    if (password == null || password.isEmpty) return false;
    return copyUserDataFromLegacyIfNeeded(password);
  }

  /// Emergency recovery method for users who already updated and lost data
  /// This method is more aggressive and will attempt multiple recovery strategies
  static Future<void> emergencyRecoverUserData() async {
    final password = dotenv.env[AssetsConstants.dbPasswordKey];
    if (password == null || password.isEmpty) {
      debugPrint('emergencyRecoverUserData: No password available');
      return;
    }

    debugPrint('emergencyRecoverUserData: Starting emergency recovery...');
    
    try {
      // Strategy 1: Try standard recovery
      await copyUserDataFromLegacyIfNeeded(password);
      
      // Strategy 2: Check for backup files that might exist
      final dir = await getApplicationDocumentsDirectory();
      final backupFiles = [
        'bible_enc.db.bak',
        'bible.db.bak',
        '.bible.db.bak',
        'bible.db.migrated',
        'bible2.db.migrated',
      ];
      
      for (final backupFile in backupFiles) {
        final backupPath = p.join(dir.path, backupFile);
        if (await File(backupPath).exists()) {
          debugPrint('emergencyRecoverUserData: Found backup file $backupFile, attempting recovery...');
          try {
            // Try to recover from backup
            await _recoverFromBackupFile(backupPath, password);
          } catch (e) {
            debugPrint('emergencyRecoverUserData: Failed to recover from $backupFile: $e');
          }
        }
      }
      
      // Strategy 3: Look for any .bak files with timestamps
      final allFiles = await dir.list().toList();
      for (final entity in allFiles) {
        if (entity is File && entity.path.contains('.bak.')) {
          debugPrint('emergencyRecoverUserData: Found timestamped backup ${entity.path}');
          try {
            await _recoverFromBackupFile(entity.path, password);
          } catch (e) {
            debugPrint('emergencyRecoverUserData: Failed to recover from ${entity.path}: $e');
          }
        }
      }
      
      debugPrint('emergencyRecoverUserData: Emergency recovery completed');
    } catch (e) {
      debugPrint('emergencyRecoverUserData: Emergency recovery failed: $e');
    }
  }

  /// Attempt to recover user data from a backup file
  static Future<void> _recoverFromBackupFile(String backupPath, String password) async {
    final newDbPath = await getNewDbPath();
    
    // Try to open the backup file
    dynamic backupDb;
    try {
      // First try as encrypted
      backupDb = await sqlcipher.openDatabase(backupPath,
          password: password, singleInstance: false);
    } catch (_) {
      try {
        // Then try as unencrypted
        backupDb = await plain.openDatabase(backupPath, singleInstance: false);
      } catch (e) {
        debugPrint('_recoverFromBackupFile: Cannot open backup file $backupPath: $e');
        return;
      }
    }

    try {
      final newDb = await sqlcipher.openDatabase(newDbPath,
          password: password, singleInstance: false);
      
      // Check if backup has user data
      bool hasUserData = false;
      for (final tableName in _userDataTables) {
        try {
          final rows = await backupDb.rawQuery("SELECT COUNT(*) as c FROM $tableName");
          final count = (rows.isNotEmpty ? (rows.first['c'] as int?) : 0) ?? 0;
          if (count > 0) {
            hasUserData = true;
            debugPrint('_recoverFromBackupFile: Found $count rows in $tableName');
            
            // Copy the data
            final data = await backupDb.query(tableName);
            final targetColumns = await _getTableColumns(newDb, tableName);
            
            for (final row in data) {
              final mappedRow = _mapAndFilterRow(tableName, row, targetColumns);
              mappedRow.remove('id'); // Remove ID to avoid conflicts
              if (mappedRow.isNotEmpty) {
                try {
                  await newDb.insert(tableName, mappedRow,
                      conflictAlgorithm: sqlcipher.ConflictAlgorithm.ignore);
                } catch (e) {
                  debugPrint('_recoverFromBackupFile: Insert error: $e');
                }
              }
            }
          }
        } catch (e) {
          debugPrint('_recoverFromBackupFile: Error processing $tableName: $e');
        }
      }
      
      if (hasUserData) {
        debugPrint('_recoverFromBackupFile: Successfully recovered user data from $backupPath');
      } else {
        debugPrint('_recoverFromBackupFile: No user data found in $backupPath');
      }
      
      await newDb.close();
    } finally {
      await backupDb?.close();
    }
  }

  /// If legacy DB still exists and current DB has no user data, copy it over.
  /// Call after migration and before deleting legacy DB files.
  static Future<bool> copyUserDataFromLegacyIfNeeded(String password) async {
    var insertedAny = false;
    final sourceDbPath = await getSourceDbPath();
    final newDbPath = await getNewDbPath();

    // Always print early so we can see *why* restore didn't happen.
    final sourceExists =
        sourceDbPath != null && await File(sourceDbPath).exists();
    final newExists = await File(newDbPath).exists();
    print(
        'copyUserDataFromLegacyIfNeeded start sourceDbPath=$sourceDbPath sourceExists=$sourceExists newDbPath=$newDbPath newExists=$newExists');

    if (!newExists) {
      print('copyUserDataFromLegacyIfNeeded: target DB missing ($newDbPath).');
      return false;
    }

    if (!sourceExists) {
      print('copyUserDataFromLegacyIfNeeded: no legacy source DB to copy.');
      return false;
    }

    final looksEncrypted = !sourceDbPath!.endsWith(_unencryptedDbName)
        ? await _isDatabaseEncrypted(sourceDbPath)
        : false;

    dynamic legacyDb;
    try {
      legacyDb = looksEncrypted
          ? await sqlcipher.openDatabase(sourceDbPath,
              password: password, singleInstance: false)
          : await plain.openDatabase(sourceDbPath, singleInstance: false);
    } catch (e) {
      print('copyUserDataFromLegacyIfNeeded: could not open legacy DB: $e');
      return false;
    }

    // singleInstance: false — the shared instance is DBHelper's connection;
    // closing it here left the whole app (My Library) on a closed DB.
    sqlcipher.Database? newDb;
    bool allCopied = true;
    try {
      newDb = await sqlcipher.openDatabase(
        newDbPath,
        password: password,
        singleInstance: false,
      );
    } catch (e) {
      print('copyUserDataFromLegacyIfNeeded: could not open new DB: $e');
      await legacyDb?.close();
      return false;
    }

    try {
      Future<bool> legacyHasTable(String name) async {
        try {
          final res = await legacyDb.rawQuery(
            "SELECT name FROM sqlite_master WHERE type='table' AND name=? LIMIT 1",
            [name],
          );
          return res.isNotEmpty;
        } catch (_) {
          return false;
        }
      }

      Future<String?> pickLegacyTable(List<String> candidates) async {
        for (final t in candidates) {
          if (await legacyHasTable(t)) return t;
        }
        return null;
      }

      final Map<String, List<String>> legacyCandidatesForTarget = {
        'bookmark': ['bookmark', 'bookmarks', 'book_mark', 'bookMark'],
        'highlight': ['highlight', 'highlights', 'high_light', 'highLight'],
        'underline': ['underline', 'underlines', 'under_line', 'underLine'],
        'save_notes': [
          'save_notes',
          'notes',
          'note',
          'saved_notes',
          'saveNotes'
        ],
        'calendar': ['calendar', 'calender'],
        'save_images': ['save_images', 'images', 'saved_images', 'saveImages'],
        'dailyVersesMainList': [
          'dailyVersesMainList',
          'daily_verses_main_list'
        ],
        'dailyVerses': ['dailyVerses', 'daily_verses'],
      };

      for (final tableName in _userDataTables) {
        // Seeded from assets/jsonFile/dailyVerse.json, not user data.
        if (tableName == 'dailyVersesMainList') continue;
        try {
          final newCountRows =
              await newDb.rawQuery("SELECT COUNT(*) as c FROM $tableName");
          final newCount = (newCountRows.isNotEmpty
                  ? (newCountRows.first['c'] as int?)
                  : 0) ??
              0;
          
          // CRITICAL FIX: Always attempt to restore user data from legacy DB
          // Even if current table has some data, legacy might have more/different data
          // Use IGNORE conflict resolution to avoid duplicates
          debugPrint('copyUserDataFromLegacyIfNeeded: $tableName current count=$newCount, checking legacy...');

          final legacyTable = await pickLegacyTable(
            legacyCandidatesForTarget[tableName] ?? [tableName],
          );
          if (legacyTable == null) continue;

          final List<Map<String, Object?>> rows =
              List<Map<String, Object?>>.from(
                  await legacyDb.query(legacyTable));
          if (rows.isEmpty) {
            debugPrint('copyUserDataFromLegacyIfNeeded: $legacyTable is empty, skipping');
            continue;
          }

          final targetColumns = await _getTableColumns(newDb, tableName);
          final mappedRows = rows
              .map((row) => _mapAndFilterRow(tableName, row, targetColumns)
                ..remove('id'))
              .where((row) => row.isNotEmpty)
              .toList();
          if (mappedRows.isEmpty) continue;

          // Rows are matched on the columns the legacy table actually has
          // (ids differ between DBs and timestamps are defaulted).
          final keyColumns = mappedRows.first.keys
              .where((c) => c != 'timestamp')
              .toList();
          if (keyColumns.isEmpty) continue;
          String keyOf(Map<String, Object?> row) =>
              keyColumns.map((c) => '${row[c]}').join('\u0001');

          // Earlier builds re-inserted every legacy row on each launch.
          final quotedKeys = keyColumns.map((c) => '"$c"').join(', ');
          await newDb.execute(
              'DELETE FROM $tableName WHERE id NOT IN (SELECT MIN(id) FROM $tableName GROUP BY $quotedKeys)');

          final existingKeys = (await newDb.query(tableName,
                  columns: keyColumns.map((c) => '"$c"').toList()))
              .map(keyOf)
              .toSet();
          final missing = <String, Map<String, Object?>>{};
          for (final row in mappedRows) {
            final key = keyOf(row);
            if (!existingKeys.contains(key)) missing[key] = row;
          }

          if (missing.isNotEmpty) {
            insertedAny = true;
            await newDb.transaction((txn) async {
              final batch = txn.batch();
              for (final row in missing.values) {
                batch.insert(tableName, row);
              }
              await batch.commit(noResult: true);
            });
          }

          final afterKeys = (await newDb.query(tableName,
                  columns: keyColumns.map((c) => '"$c"').toList()))
              .map(keyOf)
              .toSet();
          final stillMissing =
              mappedRows.where((r) => !afterKeys.contains(keyOf(r))).length;
          if (stillMissing > 0) allCopied = false;
          print(
              'copyUserDataFromLegacyIfNeeded: $tableName legacy=${rows.length} inserted=${missing.length} stillMissing=$stillMissing');
    } catch (e) {
          allCopied = false;
          print('copyUserDataFromLegacyIfNeeded: table $tableName error: $e');
        }
      }
    } finally {
      await legacyDb?.close();
      await newDb.close();
    }

    // Retire the legacy file only after every row is verified in the new DB.
    // Renamed rather than deleted so emergencyRecoverUserData can still use it.
    if (allCopied) {
      try {
        await File(sourceDbPath).rename('$sourceDbPath.migrated');
        print(
            'copyUserDataFromLegacyIfNeeded: all rows verified, renamed legacy DB to $sourceDbPath.migrated');
    } catch (e) {
        print('copyUserDataFromLegacyIfNeeded: rename legacy DB failed: $e');
      }
    }
    return insertedAny;
  }

  static Future<void> _createTables(sqlcipher.Database db) async {
    try {
      await db.execute(
          'CREATE TABLE "calendar" (id INTEGER PRIMARY KEY AUTOINCREMENT,"title" TEXT,"date" DATETIME)');
      await db.execute(
          'CREATE TABLE "verse" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER,"content" TEXT,"is_read" TEXT,"is_bookmarked" TEXT,"is_underlined" TEXT,"is_highlighted" TEXT,"is_noted" TEXT)');
      await db.execute(
          'CREATE TABLE "bookmark" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR, "plaincontent" VARCHAR,"bookName" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "save_notes" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR,"book_name" VARCHAR, "notes" VARCHAR, "plaincontent" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "highlight" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR, "plain_content" VARCHAR, verse_id VARCHAR, "book_name" VARCHAR,"color" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "underline" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER, "chapter_num" INTEGER, "verse_num" INTEGER, "content" VARCHAR, "plaincontent" VARCHAR, "bookName" VARCHAR, "timestamp" DATETIME DEFAULT CURRENT_TIMESTAMP)');
      await db.execute(
          'CREATE TABLE "book" (id INTEGER PRIMARY KEY AUTOINCREMENT,"book_num" INTEGER,"title" TEXT,"short_title" TEXT,"chapter_count" INTEGER,"read_per" TEXT)');
      await db.execute(
          'CREATE TABLE "save_images" (id INTEGER PRIMARY KEY AUTOINCREMENT,"image_path" TEXT)');
      await db.execute(
          'CREATE TABLE "dailyVersesMainList" (id INTEGER PRIMARY KEY AUTOINCREMENT,"Category_Name" TEXT,"Category_Id" INTEGER,"Book" TEXT,"Book_Id" INTEGER,"Chapter" INTEGER, "Verse" TEXT)');
      await db.execute(
          'CREATE TABLE "dailyVerses" (id INTEGER PRIMARY KEY AUTOINCREMENT,"Category_Name" TEXT,"Category_Id" INTEGER,"Book" TEXT,"Book_Id" INTEGER,"Chapter" INTEGER, "Verse" TEXT,"Date" TEXT,"Verse_Num" INTEGER )');
      await db.execute(
          'CREATE TABLE "dailyVersesnew" (id INTEGER PRIMARY KEY AUTOINCREMENT,"Category_Name" TEXT,"Category_Id" INTEGER,"Book" TEXT,"Book_Id" INTEGER,"Chapter" INTEGER, "Verse" TEXT,"Date" TEXT,"Verse_Num" INTEGER )');
    } catch (e) {
      debugPrint("testapp Error creating tables: $e");
    }
  }
}
