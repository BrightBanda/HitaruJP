import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ingrain/core/providers.dart';
import 'package:ingrain/core/storage/document_store.dart';
import 'package:ingrain/features/auth/domain/auth_repository.dart';
import 'package:ingrain/features/auth/presentation/viewmodel/auth_view_model.dart';

/// Where the learner stopped in a book: one paragraph per book, kept in their
/// account so it follows them to other devices.
class ReadingBookmarkRepository {
  static const collection = 'reading_bookmarks';

  final DocumentStore _store;
  final AuthRepository _auth;

  ReadingBookmarkRepository(this._store, this._auth);

  /// The bookmarked paragraph's index in [bookId], or null for none.
  Future<int?> get(String bookId) async {
    final uid = await _auth.ensureUid();
    final doc = await _store.getDoc(uid, collection, bookId);
    return (doc['paragraph'] as num?)?.toInt();
  }

  Future<void> set(String bookId, int paragraph) async {
    final uid = await _auth.ensureUid();
    await _store.setDoc(uid, collection, bookId, {
      'paragraph': paragraph,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> remove(String bookId) async {
    final uid = await _auth.ensureUid();
    await _store.deleteDoc(uid, collection, bookId);
  }
}

final readingBookmarkRepositoryProvider = Provider<ReadingBookmarkRepository>(
  (ref) => ReadingBookmarkRepository(
    ref.watch(documentStoreProvider),
    ref.watch(authRepositoryProvider),
  ),
);

/// A book's bookmarked paragraph, or null.
final readingBookmarkProvider = FutureProvider.family<int?, String>((
  ref,
  bookId,
) {
  ref.watch(authViewModelProvider.select((auth) => auth.uid));
  return ref.read(readingBookmarkRepositoryProvider).get(bookId);
});
