import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/money.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';
import 'package:kasa_app/features/pockets/pocket_dialogs.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Opens the ultra-minimal 4-field Quick Entry & Transfer modal.
///
/// Adapts between a modal bottom sheet on Phone (`< 768`) and a centered modal
/// dialog (`maxWidth: 480`) on Tablet/Desktop.
///
/// Strictly contains 4 core fields:
/// 1. `Amount` (integer minor units via [MoneyFormat.parseToMinor])
/// 2. `Pocket` (or `From Pocket` -> `To Pocket` on Transfer)
/// 3. `Category` (completely hidden on Transfer)
/// 4. `Note` (optional)
/// Plus a compact 1-tap `Date/Time` pill defaulting to Now.
Future<void> showQuickEntrySheet(
  BuildContext context, {
  String? initialPocketId,
  TransactionListItem? editingItem,
  String initialMode = 'expense',
}) {
  final width = MediaQuery.sizeOf(context).width;
  final isPhone = KasaBreakpoints.isPhone(width);
  final colors = KasaColors.of(context);

  if (isPhone) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: _QuickEntryContent(
          isBottomSheet: true,
          initialPocketId: initialPocketId,
          editingItem: editingItem,
          initialMode: initialMode,
        ),
      ),
    );
  }

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: _QuickEntryContent(
          isBottomSheet: false,
          initialPocketId: initialPocketId,
          editingItem: editingItem,
          initialMode: initialMode,
        ),
      ),
    ),
  );
}

class _QuickEntryContent extends StatefulWidget {
  const _QuickEntryContent({
    required this.isBottomSheet,
    this.initialPocketId,
    this.editingItem,
    required this.initialMode,
  });

  final bool isBottomSheet;
  final String? initialPocketId;
  final TransactionListItem? editingItem;
  final String initialMode;

  @override
  State<_QuickEntryContent> createState() => _QuickEntryContentState();
}

class _QuickEntryContentState extends State<_QuickEntryContent> {
  static const String _modeExpense = 'expense';
  static const String _modeIncome = 'income';
  static const String _modeTransfer = 'transfer';

  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  late String _mode;
  String? _selectedPocketId;
  String? _fromPocketId;
  String? _toPocketId;
  String? _selectedCategoryId;
  DateTime? _customOccurredAt;
  String? _errorMessage;
  bool _isSaving = false;

  bool get _isEditing => widget.editingItem != null;
  bool get _isEditingTransfer => widget.editingItem?.isTransfer ?? false;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingItem;
    if (editing != null) {
      final tx = editing.transaction;
      if (editing.isTransfer) {
        _mode = _modeTransfer;
        if (tx.type == TransactionTypes.transferOut) {
          _fromPocketId = tx.pocketId;
          _toPocketId = editing.counterpartyPocketId;
        } else {
          _fromPocketId = editing.counterpartyPocketId;
          _toPocketId = tx.pocketId;
        }
      } else {
        _mode = tx.type == TransactionTypes.income ? _modeIncome : _modeExpense;
        _selectedPocketId = tx.pocketId;
        _selectedCategoryId = tx.categoryId;
      }
      _amountController = TextEditingController(
        text: _formatEditableAmount(
          tx.amountMinor.abs(),
          editing.currencyCode,
        ),
      );
      _noteController = TextEditingController(text: tx.note ?? '');
      _customOccurredAt = tx.occurredAt.toLocal();
    } else {
      _mode = _normalizeMode(widget.initialMode);
      _selectedPocketId = widget.initialPocketId;
      _fromPocketId = widget.initialPocketId;
      _amountController = TextEditingController();
      _noteController = TextEditingController();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _normalizeMode(String raw) {
    switch (raw) {
      case _modeIncome:
        return _modeIncome;
      case _modeTransfer:
        return _modeTransfer;
      default:
        return _modeExpense;
    }
  }

  String _formatEditableAmount(int absMinor, String currencyCode) {
    final upper = currencyCode.trim().toUpperCase();
    if (upper == 'IDR') {
      return absMinor.toString();
    }
    final formatted = MoneyFormat.format(absMinor, currencyCode: currencyCode);
    if (upper == 'USD' && formatted.startsWith(r'$')) {
      return formatted.substring(1);
    }
    if (formatted.startsWith('$upper ')) {
      return formatted.substring(upper.length + 1);
    }
    return formatted;
  }

  String _currencyPrefix(String currencyCode) {
    final upper = currencyCode.trim().toUpperCase();
    if (upper == 'IDR') {
      return 'Rp';
    }
    if (upper == 'USD') {
      return r'$';
    }
    return upper;
  }

  Color _accentForMode(KasaColors colors) {
    switch (_mode) {
      case _modeIncome:
        return colors.income;
      case _modeTransfer:
        return colors.transfer;
      default:
        return colors.expense;
    }
  }

  String _saveLabel() {
    if (_isEditing) {
      return 'Save changes';
    }
    switch (_mode) {
      case _modeIncome:
        return 'Add income';
      case _modeTransfer:
        return 'Record transfer';
      default:
        return 'Add expense';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final controller = KasaScope.of(context);
    final userId = controller.userId;

    if (userId == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Sign in to record transactions.',
          style: KasaTypography.rowTitle.copyWith(color: colors.textSecondary),
        ),
      );
    }

    final modeOptions = _isEditingTransfer
        ? const [
            SegmentedOption(
              value: _modeTransfer,
              label: 'Transfer',
              icon: Icons.swap_horiz_rounded,
            ),
          ]
        : _isEditing
            ? const [
                SegmentedOption(
                  value: _modeExpense,
                  label: 'Expense',
                ),
                SegmentedOption(
                  value: _modeIncome,
                  label: 'Income',
                ),
              ]
            : const [
                SegmentedOption(
                  value: _modeExpense,
                  label: 'Expense',
                ),
                SegmentedOption(
                  value: _modeIncome,
                  label: 'Income',
                ),
                SegmentedOption(
                  value: _modeTransfer,
                  label: 'Transfer',
                ),
              ];

    return StreamBuilder<List<PocketGroupWithPockets>>(
      stream: controller.pockets.watchGroupedPockets(userId),
      builder: (context, pocketSnapshot) {
        final groups = pocketSnapshot.data ?? const [];
        final writablePockets = <PocketWithBalance>[
          for (final group in groups)
            for (final item in group.pockets)
              if (!(controller.pluangEnabled &&
                  item.pocket.pocketType == PocketTypes.investmentPluang))
                item,
        ];

        final resolvedPocket = _resolvePocket(
          writablePockets,
          _mode == _modeTransfer ? _fromPocketId : _selectedPocketId,
        );
        final resolvedToPocket = _resolveToPocket(
          writablePockets,
          resolvedPocket?.pocket.id,
          _toPocketId,
        );
        final currencyCode = resolvedPocket?.pocket.currencyCode ??
            controller.currentUser?.baseCurrency ??
            'IDR';

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            widget.isBottomSheet ? 12 : 24,
            24,
            24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isBottomSheet) ...[
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isEditing ? 'Edit transaction' : 'Quick entry',
                      style: KasaTypography.sectionTitle.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  _DateTimePill(
                    customDateTime: _customOccurredAt,
                    onTap: _pickDateTime,
                    onResetToNow: _customOccurredAt == null
                        ? null
                        : () => setState(() => _customOccurredAt = null),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (modeOptions.length > 1) ...[
                SegmentedSwitch<String>(
                  options: modeOptions,
                  selected: _mode,
                  onChanged: (next) {
                    setState(() {
                      _mode = next;
                      _selectedCategoryId = null;
                      _errorMessage = null;
                    });
                  },
                ),
                const SizedBox(height: 20),
              ],
              // Field 1: Amount (large tabular numeral, zero floating point)
              _AmountField(
                controller: _amountController,
                currencyCode: currencyCode,
                prefix: _currencyPrefix(currencyCode),
                accentColor: _accentForMode(colors),
                autofocus: !_isEditing,
              ),
              const SizedBox(height: 16),
              // Field 2: Pocket (or From Pocket -> To Pocket on Transfer)
              if (writablePockets.isEmpty && pocketSnapshot.hasData)
                _InlineHintCard(
                  icon: Icons.account_balance_wallet_outlined,
                  message:
                      'Create a writable pocket first before logging a transaction.',
                )
              else if (_mode == _modeTransfer)
                _buildTransferPockets(
                  colors: colors,
                  pockets: writablePockets,
                  fromPocket: resolvedPocket,
                  toPocket: resolvedToPocket,
                )
              else
                _buildSinglePocketDropdown(
                  colors: colors,
                  label: 'Pocket',
                  pockets: writablePockets,
                  selectedId: resolvedPocket?.pocket.id,
                  onChanged: (value) {
                    setState(() {
                      _selectedPocketId = value;
                      _errorMessage = null;
                    });
                  },
                ),
              // Field 3: Category (COMPLETELY HIDDEN on Transfer)
              if (_mode != _modeTransfer) ...[
                const SizedBox(height: 16),
                _buildCategorySection(
                  context: context,
                  colors: colors,
                  userId: userId,
                  kind: _mode,
                ),
              ],
              // Field 4: Note (optional)
              const SizedBox(height: 16),
              Text(
                'Note (optional)',
                style: KasaTypography.statusLabel.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _noteController,
                textInputAction: TextInputAction.done,
                style: KasaTypography.rowTitle.copyWith(
                  color: colors.textPrimary,
                ),
                onSubmitted: (_) {
                  if (!_isSaving) {
                    _submit(
                      userId: userId,
                      writablePockets: writablePockets,
                      resolvedPocket: resolvedPocket,
                      resolvedToPocket: resolvedToPocket,
                      currencyCode: currencyCode,
                    );
                  }
                },
                decoration: InputDecoration(
                  hintText: _mode == _modeTransfer
                      ? 'Transfer memo'
                      : 'What was this for?',
                  hintStyle: KasaTypography.rowTitle.copyWith(
                    color: colors.textMuted,
                  ),
                  filled: true,
                  fillColor: colors.surfaceSubtle,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: _accentForMode(colors)),
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.bgWarning,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.warning),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: colors.textWarning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: KasaTypography.timestamp.copyWith(
                            color: colors.textWarning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Builder(
                builder: (context) {
                  final buttonBg = _accentForMode(colors);
                  final buttonFg =
                      ThemeData.estimateBrightnessForColor(buttonBg) ==
                              Brightness.dark
                          ? colors.brandHeroInk
                          : colors.brandHero;
                  return FilledButton(
                    onPressed: _isSaving || writablePockets.isEmpty
                        ? null
                        : () => _submit(
                              userId: userId,
                              writablePockets: writablePockets,
                              resolvedPocket: resolvedPocket,
                              resolvedToPocket: resolvedToPocket,
                              currencyCode: currencyCode,
                            ),
                    style: FilledButton.styleFrom(
                      backgroundColor: buttonBg,
                      foregroundColor: buttonFg,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      _saveLabel(),
                      style: KasaTypography.rowTitle.copyWith(
                        color: buttonFg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTransferPockets({
    required KasaColors colors,
    required List<PocketWithBalance> pockets,
    required PocketWithBalance? fromPocket,
    required PocketWithBalance? toPocket,
  }) {
    if (pockets.length < 2) {
      return const _InlineHintCard(
        icon: Icons.swap_horiz_rounded,
        message: 'Create at least two writable pockets to record a transfer.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSinglePocketDropdown(
          colors: colors,
          label: 'From Pocket',
          pockets: pockets,
          selectedId: fromPocket?.pocket.id,
          onChanged: (value) {
            setState(() {
              final previousFrom = fromPocket?.pocket.id;
              _fromPocketId = value;
              if (_toPocketId == value && previousFrom != value) {
                _toPocketId = previousFrom;
              }
              _errorMessage = null;
            });
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Divider(color: colors.border, height: 1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: IconButton.outlined(
                tooltip: 'Swap pockets',
                onPressed: fromPocket == null || toPocket == null
                    ? null
                    : () {
                        setState(() {
                          final nextFrom = toPocket.pocket.id;
                          final nextTo = fromPocket.pocket.id;
                          _fromPocketId = nextFrom;
                          _toPocketId = nextTo;
                          _errorMessage = null;
                        });
                      },
                style: IconButton.styleFrom(
                  side: BorderSide(color: colors.border),
                  foregroundColor: colors.transfer,
                ),
                icon: const Icon(Icons.swap_vert_rounded, size: 18),
              ),
            ),
            Expanded(child: Divider(color: colors.border, height: 1)),
          ],
        ),
        const SizedBox(height: 8),
        _buildSinglePocketDropdown(
          colors: colors,
          label: 'To Pocket',
          pockets: pockets,
          selectedId: toPocket?.pocket.id,
          onChanged: (value) {
            setState(() {
              final previousTo = toPocket?.pocket.id;
              _toPocketId = value;
              if (_fromPocketId == value && previousTo != value) {
                _fromPocketId = previousTo;
              }
              _errorMessage = null;
            });
          },
        ),
      ],
    );
  }

  Widget _buildSinglePocketDropdown({
    required KasaColors colors,
    required String label,
    required List<PocketWithBalance> pockets,
    required String? selectedId,
    required ValueChanged<String?> onChanged,
  }) {
    final safeValue =
        pockets.any((p) => p.pocket.id == selectedId) ? selectedId : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: KasaTypography.statusLabel.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: ValueKey('$label:$safeValue'),
          initialValue: safeValue,
          isExpanded: true,
          dropdownColor: colors.surface,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: colors.textSecondary,
          ),
          style: KasaTypography.rowTitle.copyWith(color: colors.textPrimary),
          decoration: InputDecoration(
            filled: true,
            fillColor: colors.surfaceSubtle,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: colors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: colors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: _accentForMode(colors)),
            ),
          ),
          items: [
            for (final item in pockets)
              DropdownMenuItem<String>(
                value: item.pocket.id,
                child: Row(
                  children: [
                    Icon(
                      item.pocket.pocketType == PocketTypes.standard
                          ? Icons.account_balance_wallet_outlined
                          : Icons.trending_up_rounded,
                      size: 16,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.pocket.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      item.pocket.currencyCode,
                      style: KasaTypography.tabular(
                        KasaTypography.statusLabel.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildCategorySection({
    required BuildContext context,
    required KasaColors colors,
    required String userId,
    required String kind,
  }) {
    final controller = KasaScope.of(context);

    return StreamBuilder<List<CategoryRecord>>(
      stream: controller.categories.watchCategories(userId, kind: kind),
      builder: (context, snapshot) {
        final categories = snapshot.data ?? const [];
        final effectiveCategoryId =
            categories.any((c) => c.id == _selectedCategoryId)
                ? _selectedCategoryId
                : (categories.isNotEmpty ? categories.first.id : null);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Category',
                  style: KasaTypography.statusLabel.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const Spacer(),
                if (categories.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => showManageCategoriesDialog(context),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.textSecondary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 14),
                    label: Text(
                      'Manage',
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (categories.isEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.category_outlined,
                      size: 18,
                      color: colors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'No $kind categories yet.',
                        style: KasaTypography.timestamp.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => showManageCategoriesDialog(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.bgAccent,
                        foregroundColor: colors.brandAccent,
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Create category'),
                    ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final cat in categories)
                    _CategoryChip(
                      category: cat,
                      selected: cat.id == effectiveCategoryId,
                      accentColor: _accentForMode(colors),
                      onTap: () {
                        setState(() {
                          _selectedCategoryId = cat.id;
                          _errorMessage = null;
                        });
                      },
                    ),
                ],
              ),
          ],
        );
      },
    );
  }

  PocketWithBalance? _resolvePocket(
    List<PocketWithBalance> pockets,
    String? candidateId,
  ) {
    if (pockets.isEmpty) {
      return null;
    }
    if (candidateId != null) {
      for (final item in pockets) {
        if (item.pocket.id == candidateId) {
          return item;
        }
      }
    }
    return pockets.first;
  }

  PocketWithBalance? _resolveToPocket(
    List<PocketWithBalance> pockets,
    String? fromId,
    String? candidateToId,
  ) {
    if (pockets.length < 2) {
      return null;
    }
    if (candidateToId != null && candidateToId != fromId) {
      for (final item in pockets) {
        if (item.pocket.id == candidateToId) {
          return item;
        }
      }
    }
    for (final item in pockets) {
      if (item.pocket.id != fromId) {
        return item;
      }
    }
    return null;
  }

  Future<void> _pickDateTime() async {
    final base = _customOccurredAt ?? DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null || !mounted) {
      return;
    }

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted) {
      return;
    }

    setState(() {
      _customOccurredAt = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime?.hour ?? base.hour,
        pickedTime?.minute ?? base.minute,
      );
    });
  }

  Future<void> _submit({
    required String userId,
    required List<PocketWithBalance> writablePockets,
    required PocketWithBalance? resolvedPocket,
    required PocketWithBalance? resolvedToPocket,
    required String currencyCode,
  }) async {
    final parsedAmount = MoneyFormat.parseToMinor(
      _amountController.text,
      currencyCode: currencyCode,
    );
    if (parsedAmount == null || parsedAmount <= 0) {
      setState(() {
        _errorMessage = currencyCode.toUpperCase() == 'IDR'
            ? 'Enter a valid whole Rupiah amount greater than 0.'
            : 'Enter a valid positive amount for $currencyCode.';
      });
      return;
    }

    if (resolvedPocket == null) {
      setState(() {
        _errorMessage = 'Select a pocket first.';
      });
      return;
    }

    final controller = KasaScope.read(context);
    final occurredAtUtc = (_customOccurredAt ?? DateTime.now()).toUtc();
    final note = _noteController.text;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      if (_mode == _modeTransfer) {
        if (writablePockets.length < 2 || resolvedToPocket == null) {
          throw const TransferValidationException(
            'Select two different writable pockets for this transfer.',
          );
        }
        if (_isEditingTransfer) {
          final groupId = widget.editingItem!.transaction.transferGroupId;
          if (groupId == null) {
            throw const TransferValidationException(
              'Missing transfer group identifier.',
            );
          }
          await controller.transactions.updateTransfer(
            userId: userId,
            transferGroupId: groupId,
            fromPocketId: resolvedPocket.pocket.id,
            toPocketId: resolvedToPocket.pocket.id,
            amountMinor: parsedAmount,
            note: note.trim().isEmpty ? null : note,
            clearNote: note.trim().isEmpty,
            occurredAt: occurredAtUtc,
          );
        } else {
          await controller.transactions.createTransfer(
            userId: userId,
            fromPocketId: resolvedPocket.pocket.id,
            toPocketId: resolvedToPocket.pocket.id,
            amountMinor: parsedAmount,
            note: note,
            occurredAt: occurredAtUtc,
          );
        }
      } else {
        final categories = await controller.categories
            .watchCategories(userId, kind: _mode)
            .first;
        if (categories.isEmpty) {
          throw const CategoryRequiredException(
            'Create a category first before saving this transaction.',
          );
        }
        final categoryId = categories.any((c) => c.id == _selectedCategoryId)
            ? _selectedCategoryId!
            : categories.first.id;

        if (_isEditing) {
          await controller.transactions.updateTransaction(
            userId: userId,
            transactionId: widget.editingItem!.transaction.id,
            pocketId: resolvedPocket.pocket.id,
            type: _mode,
            amountMinor: parsedAmount,
            categoryId: categoryId,
            note: note.trim().isEmpty ? null : note,
            clearNote: note.trim().isEmpty,
            occurredAt: occurredAtUtc,
          );
        } else {
          await controller.transactions.createIncomeOrExpense(
            userId: userId,
            pocketId: resolvedPocket.pocket.id,
            type: _mode,
            amountMinor: parsedAmount,
            categoryId: categoryId,
            note: note,
            occurredAt: occurredAtUtc,
          );
        }
      }

      if (mounted) {
        Navigator.of(context).pop();
      }
      // Fire-and-forget silent background sync — NEVER await HTTP on save.
      unawaited(controller.syncNow());
    } on KasaException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.message;
        _isSaving = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Could not save transaction: $error';
        _isSaving = false;
      });
    }
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.controller,
    required this.currencyCode,
    required this.prefix,
    required this.accentColor,
    required this.autofocus,
  });

  final TextEditingController controller;
  final String currencyCode;
  final String prefix;
  final Color accentColor;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final isIdr = currencyCode.trim().toUpperCase() == 'IDR';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Amount',
            style: KasaTypography.statusLabel.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                prefix,
                style: KasaTypography.tabular(
                  KasaTypography.sectionTitle.copyWith(
                    color: accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: controller,
                  autofocus: autofocus,
                  keyboardType: isIdr
                      ? TextInputType.number
                      : const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      isIdr ? RegExp(r'[0-9.]') : RegExp(r'[0-9.,]'),
                    ),
                  ],
                  style: KasaTypography.tabular(
                    KasaTypography.displayAmount.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  decoration: InputDecoration(
                    hintText: isIdr ? '0' : '0.00',
                    hintStyle: KasaTypography.tabular(
                      KasaTypography.displayAmount.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DateTimePill extends StatelessWidget {
  const _DateTimePill({
    required this.customDateTime,
    required this.onTap,
    this.onResetToNow,
  });

  final DateTime? customDateTime;
  final VoidCallback onTap;
  final VoidCallback? onResetToNow;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final label = customDateTime == null
        ? 'Now'
        : DateFormat('d MMM · HH:mm').format(customDateTime!);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colors.surfaceSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 14,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: KasaTypography.tabular(
                KasaTypography.statusLabel.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (onResetToNow != null) ...[
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onResetToNow,
                child: Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: colors.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final CategoryRecord category;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final dotColor = parseCategoryColorHex(category.colorHex, accentColor);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.14)
              : colors.surfaceSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? accentColor : colors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              category.name,
              style: KasaTypography.timestamp.copyWith(
                color: selected ? colors.textPrimary : colors.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineHintCard extends StatelessWidget {
  const _InlineHintCard({
    required this.icon,
    required this.message,
  });

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: KasaTypography.timestamp.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
