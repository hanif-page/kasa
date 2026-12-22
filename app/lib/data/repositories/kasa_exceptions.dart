/// Base exception type for Kasa domain and repository errors.
sealed class KasaException implements Exception {
  const KasaException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Thrown when attempting to manually mutate a Pluang-synced pocket or its
/// transactions while Pluang sync is enabled for the user.
final class PluangReadOnlyException extends KasaException {
  const PluangReadOnlyException([
    super.message =
        'Pluang-synced pockets are read-only while Pluang sync is enabled.',
  ]);
}

/// Thrown when a transfer operation violates pairing, pocket, or sign rules.
final class TransferValidationException extends KasaException {
  const TransferValidationException(super.message);
}

/// Thrown when an income or expense transaction is missing a required category.
final class CategoryRequiredException extends KasaException {
  const CategoryRequiredException([
    super.message =
        'A category is required for income and expense transactions.',
  ]);
}

/// Thrown when a referenced entity does not exist or has been soft-deleted.
final class NotFoundException extends KasaException {
  const NotFoundException(super.message);
}

/// Thrown when user input fails domain validation constraints.
final class ValidationException extends KasaException {
  const ValidationException(super.message);
}
