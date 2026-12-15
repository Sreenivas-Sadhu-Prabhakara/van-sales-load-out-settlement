import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/book.dart';

/// What came back from storage, and whether it came back whole.
class BookLoad {
  const BookLoad.loaded(this.book) : failure = null;

  /// Storage held something the app could not read. The book is **not**
  /// opened: appending to a register that failed to load would chain new rows
  /// onto a truncated chain and destroy the old rows' proof.
  const BookLoad.unreadable(this.failure) : book = Book.empty;

  final Book book;

  /// `null` when the book loaded. Otherwise what went wrong, for the UI to
  /// show loudly.
  final String? failure;

  bool get isReadable => failure == null;
}

/// Reads and writes the whole book to this device's own storage.
///
/// One JSON document under one key. A van run is a few dozen rows and a book a
/// few thousand, so there is nothing to gain from a database engine and a lot
/// to gain from a document a person could read with their own eyes.
///
/// There is no server and no sync. Nothing in this class opens a socket.
class BookRepository {
  BookRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a device that will not hand over its storage at all. The app still
  /// runs and still reconciles; it just cannot keep anything, and says so.
  BookRepository.unavailable() : _prefs = null;

  /// Versioned, so a future format change can migrate instead of guessing.
  static const String storageKey = 'vansettle.book.v1';

  final SharedPreferences? _prefs;

  /// Whether this device gave the app somewhere to keep the book.
  bool get isPersistent => _prefs != null;

  /// Opens the stored book.
  ///
  /// A missing or empty document is a new, empty book. A document that cannot
  /// be read is **not** quietly replaced with an empty one: the register is
  /// the evidence in a shortage dispute, so the failure is handed back for the
  /// UI to shout about.
  BookLoad load() {
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return const BookLoad.loaded(Book.empty);
    try {
      return BookLoad.loaded(Book.fromJson(jsonDecode(raw) as Object?));
    } on FormatException catch (e) {
      return BookLoad.unreadable(
        'The stored van book could not be read: ${e.message}. Nothing has been '
        'changed or deleted. Do not record anything on this device until '
        'somebody has looked at the stored data.',
      );
    }
  }

  /// Writes the book. Returns false if the platform refused to store it.
  Future<bool> save(Book book) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.setString(storageKey, jsonEncode(book.toJson()));
  }
}
