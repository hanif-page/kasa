/// Exact Dart DTO mirrors of `backend/src/models/{auth,sync,pluang}.rs`.
///
/// Invariants:
/// - All monetary and FX fields are strictly `int` (minor units).
/// - All timestamps are serialized as UTC ISO-8601 strings.
/// - `PocketValuationDto.recordedDate` uses `'YYYY-MM-DD'` matching Rust `NaiveDate`.
/// - `TransactionDto.txType` serializes to JSON key `'type'` matching Rust `#[serde(rename = "type")]`.
library;

String formatUtcIso8601(DateTime dt) => dt.toUtc().toIso8601String();

String formatDateOnly(DateTime dt) {
  final utc = dt.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

DateTime parseUtcDateTime(Object? value, String field) {
  if (value is! String || value.isEmpty) {
    throw FormatException('Expected ISO-8601 string for "$field"');
  }
  return DateTime.parse(value).toUtc();
}

DateTime? parseNullableUtcDateTime(Object? value, String field) {
  if (value == null) return null;
  return parseUtcDateTime(value, field);
}

final RegExp _dateOnlyPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String parseDateOnly(Object? value, String field) {
  if (value is! String || !_dateOnlyPattern.hasMatch(value)) {
    throw FormatException('Expected YYYY-MM-DD string for "$field"');
  }
  return value;
}

int _requireInt(Object? value, String field) {
  if (value is int) return value;
  throw FormatException('Expected integer for "$field"');
}

int? _optionalInt(Object? value, String field) {
  if (value == null) return null;
  return _requireInt(value, field);
}

String _requireString(Object? value, String field) {
  if (value is String) return value;
  throw FormatException('Expected string for "$field"');
}

String? _optionalString(Object? value, String field) {
  if (value == null) return null;
  return _requireString(value, field);
}

bool _requireBool(Object? value, String field) {
  if (value is bool) return value;
  throw FormatException('Expected bool for "$field"');
}

List<T> _parseList<T>(
  Object? value,
  String field,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (value == null) return const [];
  if (value is! List) {
    throw FormatException('Expected list for "$field"');
  }
  return value.map((item) {
    if (item is! Map<String, dynamic>) {
      throw FormatException('Expected JSON object element in "$field"');
    }
    return fromJson(item);
  }).toList();
}

class AuthResponseDto {
  const AuthResponseDto({
    required this.accessToken,
    required this.userId,
    required this.email,
    required this.displayName,
    required this.baseCurrency,
    required this.cycleStartDay,
    required this.pluangEnabled,
  });

  final String accessToken;
  final String userId;
  final String email;
  final String displayName;
  final String baseCurrency;
  final int cycleStartDay;
  final bool pluangEnabled;

  factory AuthResponseDto.fromJson(Map<String, dynamic> json) {
    return AuthResponseDto(
      accessToken: _requireString(json['access_token'], 'access_token'),
      userId: _requireString(json['user_id'], 'user_id'),
      email: _requireString(json['email'], 'email'),
      displayName: _requireString(json['display_name'], 'display_name'),
      baseCurrency: _requireString(json['base_currency'], 'base_currency'),
      cycleStartDay: _requireInt(json['cycle_start_day'], 'cycle_start_day'),
      pluangEnabled: _requireBool(json['pluang_enabled'], 'pluang_enabled'),
    );
  }

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'user_id': userId,
        'email': email,
        'display_name': displayName,
        'base_currency': baseCurrency,
        'cycle_start_day': cycleStartDay,
        'pluang_enabled': pluangEnabled,
      };
}

class UserSettingsDto {
  const UserSettingsDto({
    required this.displayName,
    required this.baseCurrency,
    required this.cycleStartDay,
    required this.pluangEnabled,
    required this.updatedAt,
  });

  final String displayName;
  final String baseCurrency;
  final int cycleStartDay;
  final bool pluangEnabled;
  final DateTime updatedAt;

  factory UserSettingsDto.fromJson(Map<String, dynamic> json) {
    return UserSettingsDto(
      displayName: _requireString(json['display_name'], 'display_name'),
      baseCurrency: _requireString(json['base_currency'], 'base_currency'),
      cycleStartDay: _requireInt(json['cycle_start_day'], 'cycle_start_day'),
      pluangEnabled: json['pluang_enabled'] == null
          ? false
          : _requireBool(json['pluang_enabled'], 'pluang_enabled'),
      updatedAt: parseUtcDateTime(json['updated_at'], 'updated_at'),
    );
  }

  Map<String, dynamic> toJson() => {
        'display_name': displayName,
        'base_currency': baseCurrency,
        'cycle_start_day': cycleStartDay,
        'pluang_enabled': pluangEnabled,
        'updated_at': formatUtcIso8601(updatedAt),
      };
}

class PocketGroupDto {
  const PocketGroupDto({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String name;
  final int sortOrder;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory PocketGroupDto.fromJson(Map<String, dynamic> json) {
    return PocketGroupDto(
      id: _requireString(json['id'], 'id'),
      name: _requireString(json['name'], 'name'),
      sortOrder: _requireInt(json['sort_order'], 'sort_order'),
      updatedAt: parseUtcDateTime(json['updated_at'], 'updated_at'),
      deletedAt: parseNullableUtcDateTime(json['deleted_at'], 'deleted_at'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sort_order': sortOrder,
        'updated_at': formatUtcIso8601(updatedAt),
        'deleted_at': deletedAt == null ? null : formatUtcIso8601(deletedAt!),
      };
}

class PocketDto {
  const PocketDto({
    required this.id,
    required this.groupId,
    required this.name,
    required this.currencyCode,
    required this.pocketType,
    required this.initialBalanceMinor,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String groupId;
  final String name;
  final String currencyCode;
  final String pocketType;
  final int initialBalanceMinor;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory PocketDto.fromJson(Map<String, dynamic> json) {
    return PocketDto(
      id: _requireString(json['id'], 'id'),
      groupId: _requireString(json['group_id'], 'group_id'),
      name: _requireString(json['name'], 'name'),
      currencyCode: _requireString(json['currency_code'], 'currency_code'),
      pocketType: _requireString(json['pocket_type'], 'pocket_type'),
      initialBalanceMinor: _requireInt(
        json['initial_balance_minor'],
        'initial_balance_minor',
      ),
      updatedAt: parseUtcDateTime(json['updated_at'], 'updated_at'),
      deletedAt: parseNullableUtcDateTime(json['deleted_at'], 'deleted_at'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'name': name,
        'currency_code': currencyCode,
        'pocket_type': pocketType,
        'initial_balance_minor': initialBalanceMinor,
        'updated_at': formatUtcIso8601(updatedAt),
        'deleted_at': deletedAt == null ? null : formatUtcIso8601(deletedAt!),
      };
}

class CategoryDto {
  const CategoryDto({
    required this.id,
    required this.name,
    required this.kind,
    this.icon,
    this.colorHex,
    required this.sortOrder,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String kind;
  final String? icon;
  final String? colorHex;
  final int sortOrder;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CategoryDto.fromJson(Map<String, dynamic> json) {
    return CategoryDto(
      id: _requireString(json['id'], 'id'),
      name: _requireString(json['name'], 'name'),
      kind: _requireString(json['kind'], 'kind'),
      icon: _optionalString(json['icon'], 'icon'),
      colorHex: _optionalString(json['color_hex'], 'color_hex'),
      sortOrder: _requireInt(json['sort_order'], 'sort_order'),
      updatedAt: parseUtcDateTime(json['updated_at'], 'updated_at'),
      deletedAt: parseNullableUtcDateTime(json['deleted_at'], 'deleted_at'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'icon': icon,
        'color_hex': colorHex,
        'sort_order': sortOrder,
        'updated_at': formatUtcIso8601(updatedAt),
        'deleted_at': deletedAt == null ? null : formatUtcIso8601(deletedAt!),
      };
}

class TransactionDto {
  const TransactionDto({
    required this.id,
    required this.pocketId,
    required this.txType,
    required this.amountMinor,
    this.categoryId,
    this.transferGroupId,
    this.note,
    required this.occurredAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String pocketId;
  final String txType;
  final int amountMinor;
  final String? categoryId;
  final String? transferGroupId;
  final String? note;
  final DateTime occurredAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory TransactionDto.fromJson(Map<String, dynamic> json) {
    return TransactionDto(
      id: _requireString(json['id'], 'id'),
      pocketId: _requireString(json['pocket_id'], 'pocket_id'),
      txType: _requireString(json['type'], 'type'),
      amountMinor: _requireInt(json['amount_minor'], 'amount_minor'),
      categoryId: _optionalString(json['category_id'], 'category_id'),
      transferGroupId: _optionalString(
        json['transfer_group_id'],
        'transfer_group_id',
      ),
      note: _optionalString(json['note'], 'note'),
      occurredAt: parseUtcDateTime(json['occurred_at'], 'occurred_at'),
      updatedAt: parseUtcDateTime(json['updated_at'], 'updated_at'),
      deletedAt: parseNullableUtcDateTime(json['deleted_at'], 'deleted_at'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'pocket_id': pocketId,
        'type': txType,
        'amount_minor': amountMinor,
        'category_id': categoryId,
        'transfer_group_id': transferGroupId,
        'note': note,
        'occurred_at': formatUtcIso8601(occurredAt),
        'updated_at': formatUtcIso8601(updatedAt),
        'deleted_at': deletedAt == null ? null : formatUtcIso8601(deletedAt!),
      };
}

class PocketValuationDto {
  const PocketValuationDto({
    required this.id,
    required this.pocketId,
    required this.recordedDate,
    required this.marketValueMinor,
    this.usdValueCents,
    this.fxRateIdr,
    required this.updatedAt,
  });

  final String id;
  final String pocketId;

  /// ISO calendar date string formatted as `'YYYY-MM-DD'`.
  final String recordedDate;
  final int marketValueMinor;
  final int? usdValueCents;
  final int? fxRateIdr;
  final DateTime updatedAt;

  factory PocketValuationDto.fromJson(Map<String, dynamic> json) {
    return PocketValuationDto(
      id: _requireString(json['id'], 'id'),
      pocketId: _requireString(json['pocket_id'], 'pocket_id'),
      recordedDate: parseDateOnly(json['recorded_date'], 'recorded_date'),
      marketValueMinor: _requireInt(
        json['market_value_minor'],
        'market_value_minor',
      ),
      usdValueCents: _optionalInt(json['usd_value_cents'], 'usd_value_cents'),
      fxRateIdr: _optionalInt(json['fx_rate_idr'], 'fx_rate_idr'),
      updatedAt: parseUtcDateTime(json['updated_at'], 'updated_at'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'pocket_id': pocketId,
        'recorded_date': parseDateOnly(recordedDate, 'recorded_date'),
        'market_value_minor': marketValueMinor,
        'usd_value_cents': usdValueCents,
        'fx_rate_idr': fxRateIdr,
        'updated_at': formatUtcIso8601(updatedAt),
      };
}

class SyncPushRequestDto {
  const SyncPushRequestDto({
    this.userSettings,
    this.pocketGroups = const [],
    this.pockets = const [],
    this.categories = const [],
    this.transactions = const [],
    this.pocketValuations = const [],
  });

  final UserSettingsDto? userSettings;
  final List<PocketGroupDto> pocketGroups;
  final List<PocketDto> pockets;
  final List<CategoryDto> categories;
  final List<TransactionDto> transactions;
  final List<PocketValuationDto> pocketValuations;

  bool get isEmpty =>
      userSettings == null &&
      pocketGroups.isEmpty &&
      pockets.isEmpty &&
      categories.isEmpty &&
      transactions.isEmpty &&
      pocketValuations.isEmpty;

  int get totalCount =>
      (userSettings == null ? 0 : 1) +
      pocketGroups.length +
      pockets.length +
      categories.length +
      transactions.length +
      pocketValuations.length;

  factory SyncPushRequestDto.fromJson(Map<String, dynamic> json) {
    final settingsRaw = json['user_settings'];
    final UserSettingsDto? userSettings;
    if (settingsRaw == null) {
      userSettings = null;
    } else if (settingsRaw is Map<String, dynamic>) {
      userSettings = UserSettingsDto.fromJson(settingsRaw);
    } else {
      throw const FormatException('Expected object for "user_settings"');
    }
    return SyncPushRequestDto(
      userSettings: userSettings,
      pocketGroups: _parseList(
        json['pocket_groups'],
        'pocket_groups',
        PocketGroupDto.fromJson,
      ),
      pockets: _parseList(json['pockets'], 'pockets', PocketDto.fromJson),
      categories: _parseList(
        json['categories'],
        'categories',
        CategoryDto.fromJson,
      ),
      transactions: _parseList(
        json['transactions'],
        'transactions',
        TransactionDto.fromJson,
      ),
      pocketValuations: _parseList(
        json['pocket_valuations'],
        'pocket_valuations',
        PocketValuationDto.fromJson,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'user_settings': userSettings?.toJson(),
        'pocket_groups': pocketGroups.map((e) => e.toJson()).toList(),
        'pockets': pockets.map((e) => e.toJson()).toList(),
        'categories': categories.map((e) => e.toJson()).toList(),
        'transactions': transactions.map((e) => e.toJson()).toList(),
        'pocket_valuations': pocketValuations.map((e) => e.toJson()).toList(),
      };
}

class SyncPushResponseDto {
  const SyncPushResponseDto({
    required this.syncedAt,
    required this.appliedCount,
  });

  final DateTime syncedAt;
  final int appliedCount;

  factory SyncPushResponseDto.fromJson(Map<String, dynamic> json) {
    return SyncPushResponseDto(
      syncedAt: parseUtcDateTime(json['synced_at'], 'synced_at'),
      appliedCount: _requireInt(json['applied_count'], 'applied_count'),
    );
  }

  Map<String, dynamic> toJson() => {
        'synced_at': formatUtcIso8601(syncedAt),
        'applied_count': appliedCount,
      };
}

class SyncPullResponseDto {
  const SyncPullResponseDto({
    required this.syncedAt,
    this.userSettings,
    this.pocketGroups = const [],
    this.pockets = const [],
    this.categories = const [],
    this.transactions = const [],
    this.pocketValuations = const [],
  });

  final DateTime syncedAt;
  final UserSettingsDto? userSettings;
  final List<PocketGroupDto> pocketGroups;
  final List<PocketDto> pockets;
  final List<CategoryDto> categories;
  final List<TransactionDto> transactions;
  final List<PocketValuationDto> pocketValuations;

  int get totalCount =>
      (userSettings == null ? 0 : 1) +
      pocketGroups.length +
      pockets.length +
      categories.length +
      transactions.length +
      pocketValuations.length;

  factory SyncPullResponseDto.fromJson(Map<String, dynamic> json) {
    final settingsRaw = json['user_settings'];
    final UserSettingsDto? userSettings;
    if (settingsRaw == null) {
      userSettings = null;
    } else if (settingsRaw is Map<String, dynamic>) {
      userSettings = UserSettingsDto.fromJson(settingsRaw);
    } else {
      throw const FormatException('Expected object for "user_settings"');
    }
    return SyncPullResponseDto(
      syncedAt: parseUtcDateTime(json['synced_at'], 'synced_at'),
      userSettings: userSettings,
      pocketGroups: _parseList(
        json['pocket_groups'],
        'pocket_groups',
        PocketGroupDto.fromJson,
      ),
      pockets: _parseList(json['pockets'], 'pockets', PocketDto.fromJson),
      categories: _parseList(
        json['categories'],
        'categories',
        CategoryDto.fromJson,
      ),
      transactions: _parseList(
        json['transactions'],
        'transactions',
        TransactionDto.fromJson,
      ),
      pocketValuations: _parseList(
        json['pocket_valuations'],
        'pocket_valuations',
        PocketValuationDto.fromJson,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'synced_at': formatUtcIso8601(syncedAt),
        'user_settings': userSettings?.toJson(),
        'pocket_groups': pocketGroups.map((e) => e.toJson()).toList(),
        'pockets': pockets.map((e) => e.toJson()).toList(),
        'categories': categories.map((e) => e.toJson()).toList(),
        'transactions': transactions.map((e) => e.toJson()).toList(),
        'pocket_valuations': pocketValuations.map((e) => e.toJson()).toList(),
      };
}

class PluangStatusDto {
  const PluangStatusDto({
    required this.enabled,
    required this.status,
    this.lastSyncedAt,
    required this.cachedValuationsCount,
  });

  final bool enabled;
  final String status;
  final DateTime? lastSyncedAt;
  final int cachedValuationsCount;

  factory PluangStatusDto.fromJson(Map<String, dynamic> json) {
    return PluangStatusDto(
      enabled: _requireBool(json['enabled'], 'enabled'),
      status: _requireString(json['status'], 'status'),
      lastSyncedAt: parseNullableUtcDateTime(
        json['last_synced_at'],
        'last_synced_at',
      ),
      cachedValuationsCount: _requireInt(
        json['cached_valuations_count'],
        'cached_valuations_count',
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'status': status,
        'last_synced_at':
            lastSyncedAt == null ? null : formatUtcIso8601(lastSyncedAt!),
        'cached_valuations_count': cachedValuationsCount,
      };
}

class PluangToggleRequestDto {
  const PluangToggleRequestDto({required this.enabled});

  final bool enabled;

  factory PluangToggleRequestDto.fromJson(Map<String, dynamic> json) {
    return PluangToggleRequestDto(
      enabled: _requireBool(json['enabled'], 'enabled'),
    );
  }

  Map<String, dynamic> toJson() => {'enabled': enabled};
}

class PluangConnectDto {
  const PluangConnectDto({
    required this.authorizationUrl,
    required this.state,
  });

  final String authorizationUrl;
  final String state;

  factory PluangConnectDto.fromJson(Map<String, dynamic> json) {
    return PluangConnectDto(
      authorizationUrl: _requireString(
        json['authorization_url'],
        'authorization_url',
      ),
      state: _requireString(json['state'], 'state'),
    );
  }

  Map<String, dynamic> toJson() => {
        'authorization_url': authorizationUrl,
        'state': state,
      };
}

class PluangSyncResponseDto {
  const PluangSyncResponseDto({
    required this.status,
    required this.syncedPockets,
    required this.syncedValuations,
    this.lastSyncedAt,
  });

  final String status;
  final int syncedPockets;
  final int syncedValuations;
  final DateTime? lastSyncedAt;

  factory PluangSyncResponseDto.fromJson(Map<String, dynamic> json) {
    return PluangSyncResponseDto(
      status: _requireString(json['status'], 'status'),
      syncedPockets: _requireInt(json['synced_pockets'], 'synced_pockets'),
      syncedValuations: _requireInt(
        json['synced_valuations'],
        'synced_valuations',
      ),
      lastSyncedAt: parseNullableUtcDateTime(
        json['last_synced_at'],
        'last_synced_at',
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'status': status,
        'synced_pockets': syncedPockets,
        'synced_valuations': syncedValuations,
        'last_synced_at':
            lastSyncedAt == null ? null : formatUtcIso8601(lastSyncedAt!),
      };
}
