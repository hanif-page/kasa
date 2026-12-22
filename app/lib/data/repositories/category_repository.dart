import 'package:drift/drift.dart';
import 'package:kasa_app/core/ids.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';

/// Supported category kinds matching `categories.kind` in PostgreSQL.
abstract final class CategoryKinds {
  static const String income = 'income';
  static const String expense = 'expense';

  static const Set<String> all = {income, expense};
}

/// Local-first Drift repository for user-defined categories.
///
/// New users strictly start with ZERO pre-seeded default categories.
class CategoryRepository {
  CategoryRepository(this._db);

  final AppDatabase _db;

  /// Watches all non-deleted categories for [userId], optionally filtered by [kind].
  Stream<List<CategoryRecord>> watchCategories(String userId, {String? kind}) {
    if (kind != null && !CategoryKinds.all.contains(kind)) {
      throw ValidationException('Unsupported category kind: $kind');
    }

    final query = _db.select(_db.categories)
      ..where((t) {
        final base = t.userId.equals(userId) & t.deletedAt.isNull();
        return kind != null ? base & t.kind.equals(kind) : base;
      })
      ..orderBy([
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.name),
      ]);

    return query.watch();
  }

  /// Creates a new custom category locally and marks it dirty for sync.
  Future<CategoryRecord> createCategory({
    required String userId,
    required String name,
    required String kind,
    String? icon,
    String? colorHex,
    int? sortOrder,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Category name cannot be empty.');
    }
    if (!CategoryKinds.all.contains(kind)) {
      throw ValidationException('Unsupported category kind: $kind');
    }

    final now = DateTime.now().toUtc();
    final resolvedSortOrder = sortOrder ?? await _nextSortOrder(userId, kind);
    final id = KasaIds.newId();

    await _db.into(_db.categories).insert(
          CategoriesCompanion.insert(
            id: id,
            userId: userId,
            name: trimmedName,
            kind: kind,
            icon: Value(icon?.trim().isEmpty ?? true ? null : icon!.trim()),
            colorHex: Value(
              colorHex?.trim().isEmpty ?? true ? null : colorHex!.trim(),
            ),
            sortOrder: Value(resolvedSortOrder),
            updatedAt: now,
            deletedAt: const Value.absent(),
            isDirty: const Value(true),
          ),
        );

    return (_db.select(_db.categories)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  /// Updates an active category locally and marks it dirty for sync.
  Future<CategoryRecord> updateCategory({
    required String userId,
    required String categoryId,
    String? name,
    String? kind,
    String? icon,
    bool clearIcon = false,
    String? colorHex,
    bool clearColorHex = false,
    int? sortOrder,
  }) async {
    final existing = await _requireActiveCategory(userId, categoryId);

    final String? trimmedName;
    if (name != null) {
      trimmedName = name.trim();
      if (trimmedName.isEmpty) {
        throw const ValidationException('Category name cannot be empty.');
      }
    } else {
      trimmedName = null;
    }

    if (kind != null && !CategoryKinds.all.contains(kind)) {
      throw ValidationException('Unsupported category kind: $kind');
    }

    final Value<String?> iconValue;
    if (clearIcon) {
      iconValue = const Value(null);
    } else if (icon != null) {
      final trimmed = icon.trim();
      iconValue = Value(trimmed.isEmpty ? null : trimmed);
    } else {
      iconValue = const Value.absent();
    }

    final Value<String?> colorValue;
    if (clearColorHex) {
      colorValue = const Value(null);
    } else if (colorHex != null) {
      final trimmed = colorHex.trim();
      colorValue = Value(trimmed.isEmpty ? null : trimmed);
    } else {
      colorValue = const Value.absent();
    }

    final now = DateTime.now().toUtc();
    await (_db.update(_db.categories)
          ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
        .write(
      CategoriesCompanion(
        name: trimmedName != null ? Value(trimmedName) : const Value.absent(),
        kind: kind != null ? Value(kind) : const Value.absent(),
        icon: iconValue,
        colorHex: colorValue,
        sortOrder: sortOrder != null ? Value(sortOrder) : const Value.absent(),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );

    return (_db.select(_db.categories)..where((t) => t.id.equals(existing.id)))
        .getSingle();
  }

  /// Soft-deletes a category locally and marks it dirty for sync.
  Future<void> softDeleteCategory({
    required String userId,
    required String categoryId,
  }) async {
    final existing = await _requireActiveCategory(userId, categoryId);
    final now = DateTime.now().toUtc();

    await (_db.update(_db.categories)
          ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
        .write(
      CategoriesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }

  Future<int> _nextSortOrder(String userId, String kind) async {
    final existing = await (_db.select(_db.categories)
          ..where(
            (t) =>
                t.userId.equals(userId) &
                t.kind.equals(kind) &
                t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.sortOrder)])
          ..limit(1))
        .getSingleOrNull();
    return existing == null ? 0 : existing.sortOrder + 1;
  }

  Future<CategoryRecord> _requireActiveCategory(
    String userId,
    String categoryId,
  ) async {
    final category = await (_db.select(_db.categories)
          ..where(
            (t) =>
                t.id.equals(categoryId) &
                t.userId.equals(userId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (category == null) {
      throw NotFoundException('Category not found: $categoryId');
    }
    return category;
  }
}
