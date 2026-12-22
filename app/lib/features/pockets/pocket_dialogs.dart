import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/money.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/category_repository.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Named Material icon option persisted as a string key in `categories.icon`.
class CategoryIconOption {
  const CategoryIconOption(this.key, this.label, this.icon);

  final String key;
  final String label;
  final IconData icon;
}

/// Curated icon options for user-defined categories.
const List<CategoryIconOption> kCategoryIconOptions = [
  CategoryIconOption('tag', 'General', Icons.label_outline_rounded),
  CategoryIconOption('restaurant', 'Food', Icons.restaurant_rounded),
  CategoryIconOption('coffee', 'Coffee', Icons.local_cafe_rounded),
  CategoryIconOption('shopping_bag', 'Shopping', Icons.shopping_bag_outlined),
  CategoryIconOption('cart', 'Groceries', Icons.shopping_cart_outlined),
  CategoryIconOption(
      'directions_car', 'Transport', Icons.directions_car_outlined),
  CategoryIconOption('home', 'Housing', Icons.home_outlined),
  CategoryIconOption('bolt', 'Utilities', Icons.bolt_rounded),
  CategoryIconOption('phone', 'Telecom', Icons.smartphone_rounded),
  CategoryIconOption('medical', 'Health', Icons.medical_services_outlined),
  CategoryIconOption('school', 'Education', Icons.school_outlined),
  CategoryIconOption('movie', 'Leisure', Icons.movie_outlined),
  CategoryIconOption('flight', 'Travel', Icons.flight_rounded),
  CategoryIconOption('wallet', 'Salary', Icons.account_balance_wallet_outlined),
  CategoryIconOption('work', 'Freelance', Icons.work_outline_rounded),
  CategoryIconOption('trending_up', 'Returns', Icons.trending_up_rounded),
  CategoryIconOption('redeem', 'Gift', Icons.card_giftcard_rounded),
  CategoryIconOption('savings', 'Savings', Icons.savings_outlined),
];

/// Curated fintech swatch colors persisted as hex strings in `categories.color_hex`.
class CategoryColorSwatch {
  const CategoryColorSwatch(this.hex, this.color, this.label);

  final String hex;
  final Color color;
  final String label;
}

const List<CategoryColorSwatch> kCategoryColorSwatches = [
  CategoryColorSwatch('#059669', Color(0xFF059669), 'Emerald'),
  CategoryColorSwatch('#10B981', Color(0xFF10B981), 'Mint'),
  CategoryColorSwatch('#0D9488', Color(0xFF0D9488), 'Teal'),
  CategoryColorSwatch('#2563EB', Color(0xFF2563EB), 'Blue'),
  CategoryColorSwatch('#4F46E5', Color(0xFF4F46E5), 'Indigo'),
  CategoryColorSwatch('#7C3AED', Color(0xFF7C3AED), 'Violet'),
  CategoryColorSwatch('#DB2777', Color(0xFFDB2777), 'Pink'),
  CategoryColorSwatch('#DC2626', Color(0xFFDC2626), 'Red'),
  CategoryColorSwatch('#D97706', Color(0xFFD97706), 'Amber'),
  CategoryColorSwatch('#475569', Color(0xFF475569), 'Slate'),
];

/// Resolves a stored category icon key to its Material [IconData].
IconData categoryIconData(String? key) {
  if (key == null || key.isEmpty) {
    return Icons.label_outline_rounded;
  }
  for (final option in kCategoryIconOptions) {
    if (option.key == key) {
      return option.icon;
    }
  }
  return Icons.label_outline_rounded;
}

/// Resolves a stored `#RRGGBB` category color hex string safely with [fallback].
Color parseCategoryColorHex(String? hex, Color fallback) {
  if (hex == null || hex.isEmpty) {
    return fallback;
  }
  final normalized = hex.replaceFirst('#', '').trim();
  if (normalized.length == 6) {
    final parsed = int.tryParse('FF$normalized', radix: 16);
    if (parsed != null) {
      return Color(parsed);
    }
  } else if (normalized.length == 8) {
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed != null) {
      return Color(parsed);
    }
  }
  return fallback;
}

/// Creates or renames a pocket group locally and triggers non-blocking sync.
Future<void> showCreateGroupDialog(
  BuildContext context, {
  PocketGroupRecord? editingGroup,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _CreateGroupDialog(editingGroup: editingGroup),
  );
}

/// Creates or edits a standard or manual investment pocket.
///
/// Blocks editing if [editingPocket] is `investment_pluang` while Pluang sync
/// is enabled for the user.
Future<void> showCreateOrEditPocketDialog(
  BuildContext context, {
  String? groupId,
  PocketRecord? editingPocket,
}) {
  final controller = KasaScope.read(context);
  if (editingPocket != null &&
      editingPocket.pocketType == PocketTypes.investmentPluang &&
      controller.pluangEnabled) {
    return _showPluangReadOnlyDialog(context, editingPocket.name);
  }

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _PocketFormDialog(
      initialGroupId: groupId,
      editingPocket: editingPocket,
      manualInvestmentOnly: false,
    ),
  );
}

/// Opens the dedicated Manual Investment dialog (`investment_manual`) for
/// non-Pluang assets such as Gold, Mutual Funds (Reksa Dana), or Bonds.
Future<void> showManualInvestmentDialog(
  BuildContext context, {
  PocketRecord? editingPocket,
}) {
  final controller = KasaScope.read(context);
  if (editingPocket != null &&
      editingPocket.pocketType == PocketTypes.investmentPluang &&
      controller.pluangEnabled) {
    return _showPluangReadOnlyDialog(context, editingPocket.name);
  }

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _PocketFormDialog(
      initialGroupId: editingPocket?.groupId,
      editingPocket: editingPocket,
      manualInvestmentOnly: true,
    ),
  );
}

/// Full CRUD dialog for user-defined `income` and `expense` categories.
Future<void> showManageCategoriesDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => const _ManageCategoriesDialog(),
  );
}

/// Shared confirmation dialog for soft-deleting a pocket.
Future<bool> confirmSoftDeletePocket(
  BuildContext context,
  PocketRecord pocket,
) async {
  final colors = KasaColors.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete pocket?'),
      content: Text(
        '“${pocket.name}” will be removed from your active pockets. Deletions sync across your devices.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: colors.expense,
            foregroundColor: colors.brandOnPrimary,
          ),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

Future<void> _showPluangReadOnlyDialog(
  BuildContext context,
  String pocketName,
) {
  final colors = KasaColors.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.lock_outline_rounded, size: 20, color: colors.textWarning),
          const SizedBox(width: 8),
          const Expanded(child: Text('Pluang Read-Only Pocket')),
        ],
      ),
      content: Text(
        '“$pocketName” is automatically managed by Pluang Sync while the integration is enabled. '
        'To edit or remove it manually, turn off Pluang Sync in Settings.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Got it'),
        ),
      ],
    ),
  );
}

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog({this.editingGroup});

  final PocketGroupRecord? editingGroup;

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  late final TextEditingController _nameController;
  String? _error;
  bool _saving = false;

  bool get _isEditing => widget.editingGroup != null;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.editingGroup?.name ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) {
      setState(() => _error = 'Please sign in first.');
      return;
    }

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a group name.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_isEditing) {
        await controller.pockets.renameGroup(
          userId: userId,
          groupId: widget.editingGroup!.id,
          name: name,
        );
      } else {
        await controller.pockets.createGroup(userId: userId, name: name);
      }
      unawaited(controller.syncNow());
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on KasaException catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);

    return AlertDialog(
      title: Text(_isEditing ? 'Rename Pocket Group' : 'New Pocket Group'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Group related pockets like Cash & E-Wallet, Bank Accounts, or Investments.',
              style: KasaTypography.timestamp.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Group Name',
                hintText: 'e.g. Bank Accounts',
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_isEditing ? 'Save' : 'Create Group'),
        ),
      ],
    );
  }
}

class _PocketFormDialog extends StatefulWidget {
  const _PocketFormDialog({
    required this.initialGroupId,
    required this.editingPocket,
    required this.manualInvestmentOnly,
  });

  final String? initialGroupId;
  final PocketRecord? editingPocket;
  final bool manualInvestmentOnly;

  @override
  State<_PocketFormDialog> createState() => _PocketFormDialogState();
}

class _PocketFormDialogState extends State<_PocketFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late final TextEditingController _newGroupController;

  String? _selectedGroupId;
  late String _pocketType;
  bool _creatingInlineGroup = false;
  String? _error;
  bool _saving = false;
  bool _initializedGroup = false;

  bool get _isEditing => widget.editingPocket != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingPocket;
    _nameController = TextEditingController(text: editing?.name ?? '');
    _balanceController = TextEditingController(
      text: editing != null ? _initialBalanceInputText(editing) : '',
    );
    _newGroupController = TextEditingController(
      text: widget.manualInvestmentOnly ? 'Investments' : '',
    );
    _selectedGroupId = editing?.groupId ?? widget.initialGroupId;
    if (widget.manualInvestmentOnly) {
      _pocketType = PocketTypes.investmentManual;
    } else {
      _pocketType = editing?.pocketType ?? PocketTypes.standard;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _newGroupController.dispose();
    super.dispose();
  }

  String _initialBalanceInputText(PocketRecord editing) {
    final code = editing.currencyCode.toUpperCase();
    final formatted = MoneyFormat.format(
      editing.initialBalanceMinor,
      currencyCode: code,
    );
    if (code == 'USD') {
      return formatted.replaceFirst(r'$', '').replaceAll(',', '');
    }
    return formatted.replaceFirst('Rp', '').replaceAll('.', '');
  }

  Future<void> _submit(
    List<PocketGroupWithPockets> groups,
    String currencyCode,
  ) async {
    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) {
      setState(() => _error = 'Please sign in first.');
      return;
    }

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a pocket name.');
      return;
    }

    final rawBalance = _balanceController.text.trim();
    final int initialBalanceMinor;
    if (rawBalance.isEmpty) {
      initialBalanceMinor = 0;
    } else {
      final parsed = MoneyFormat.parseToMinor(
        rawBalance,
        currencyCode: currencyCode,
      );
      if (parsed == null) {
        setState(() => _error = 'Enter a valid $currencyCode amount.');
        return;
      }
      if (parsed < 0) {
        setState(() => _error = 'Initial balance cannot be negative.');
        return;
      }
      initialBalanceMinor = parsed;
    }

    final mustCreateGroup = groups.isEmpty || _creatingInlineGroup;
    if (mustCreateGroup && _newGroupController.text.trim().isEmpty) {
      setState(() => _error = 'Enter a group name for this pocket.');
      return;
    }

    if (!mustCreateGroup &&
        (_selectedGroupId == null || _selectedGroupId!.isEmpty)) {
      setState(() => _error = 'Select a pocket group.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      String groupId;
      if (mustCreateGroup) {
        final group = await controller.pockets.createGroup(
          userId: userId,
          name: _newGroupController.text.trim(),
        );
        groupId = group.id;
      } else {
        groupId = _selectedGroupId!;
      }

      if (_isEditing) {
        await controller.pockets.updatePocket(
          userId: userId,
          pocketId: widget.editingPocket!.id,
          groupId: groupId,
          name: name,
          pocketType: _pocketType,
          initialBalanceMinor: initialBalanceMinor,
        );
      } else {
        await controller.pockets.createPocket(
          userId: userId,
          groupId: groupId,
          name: name,
          currencyCode: currencyCode,
          pocketType: _pocketType,
          initialBalanceMinor: initialBalanceMinor,
        );
      }

      unawaited(controller.syncNow());
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on KasaException catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.message;
        });
      }
    }
  }

  Future<void> _deleteEditingPocket() async {
    final editing = widget.editingPocket;
    if (editing == null) return;
    final confirmed = await confirmSoftDeletePocket(context, editing);
    if (!confirmed || !mounted) return;

    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await controller.pockets.softDeletePocket(
        userId: userId,
        pocketId: editing.id,
      );
      unawaited(controller.syncNow());
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on KasaException catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final userId = controller.userId ?? '';
    final currencyCode = widget.editingPocket?.currencyCode ??
        controller.currentUser?.baseCurrency ??
        'IDR';

    final title = widget.manualInvestmentOnly
        ? (_isEditing ? 'Edit Manual Investment' : 'Add Manual Investment')
        : (_isEditing ? 'Edit Pocket' : 'New Pocket');

    return StreamBuilder<List<PocketGroupWithPockets>>(
      stream: controller.pockets.watchGroupedPockets(userId),
      builder: (context, snapshot) {
        final groups = snapshot.data ?? const <PocketGroupWithPockets>[];

        if (!_initializedGroup && groups.isNotEmpty) {
          _initializedGroup = true;
          final hasSelected = groups.any((g) => g.group.id == _selectedGroupId);
          if (!hasSelected) {
            if (widget.manualInvestmentOnly) {
              final investGroup = groups.where(
                (g) => g.group.name.toLowerCase().contains('invest'),
              );
              _selectedGroupId = investGroup.isNotEmpty
                  ? investGroup.first.group.id
                  : groups.first.group.id;
            } else {
              _selectedGroupId = groups.first.group.id;
            }
          }
        }

        final showNewGroupInput = groups.isEmpty || _creatingInlineGroup;
        final isPluangDisabledPocket =
            widget.editingPocket?.pocketType == PocketTypes.investmentPluang;

        return AlertDialog(
          title: Row(
            children: [
              if (widget.manualInvestmentOnly) ...[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: colors.bgAccent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.trending_up_rounded,
                    size: 18,
                    color: colors.brandAccent,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(child: Text(title)),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.manualInvestmentOnly) ...[
                    Text(
                      'Track non-Pluang investments like Gold, Mutual Funds (Reksa Dana), or Bonds with full manual control.',
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!widget.manualInvestmentOnly &&
                      !isPluangDisabledPocket) ...[
                    SegmentedSwitch<String>(
                      options: const [
                        SegmentedOption(
                          value: PocketTypes.standard,
                          label: 'Standard',
                          icon: Icons.account_balance_wallet_outlined,
                        ),
                        SegmentedOption(
                          value: PocketTypes.investmentManual,
                          label: 'Investment',
                          icon: Icons.trending_up_rounded,
                        ),
                      ],
                      selected: _pocketType,
                      onChanged: (value) => setState(() => _pocketType = value),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _nameController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: widget.manualInvestmentOnly
                          ? 'Investment Name'
                          : 'Pocket Name',
                      hintText: widget.manualInvestmentOnly
                          ? 'e.g. Antam Gold, Reksa Dana'
                          : 'e.g. BCA Checking, Cash Wallet',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (groups.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            showNewGroupInput ? 'New Group' : 'Pocket Group',
                            style: KasaTypography.statusLabel.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _creatingInlineGroup = !_creatingInlineGroup;
                              _error = null;
                            });
                          },
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            showNewGroupInput
                                ? 'Choose Existing'
                                : '+ New Group',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                  if (showNewGroupInput)
                    TextField(
                      controller: _newGroupController,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: groups.isEmpty ? 'Pocket Group' : null,
                        hintText: widget.manualInvestmentOnly
                            ? 'e.g. Investments'
                            : 'e.g. Bank Accounts',
                      ),
                    )
                  else
                    DropdownButtonFormField<String>(
                      initialValue:
                          groups.any((g) => g.group.id == _selectedGroupId)
                              ? _selectedGroupId
                              : groups.first.group.id,
                      decoration: const InputDecoration(),
                      items: [
                        for (final item in groups)
                          DropdownMenuItem(
                            value: item.group.id,
                            child: Text(item.group.name),
                          ),
                      ],
                      onChanged: (value) {
                        setState(() => _selectedGroupId = value);
                      },
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _balanceController,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: currencyCode == 'USD',
                    ),
                    style: KasaTypography.tabular(
                      KasaTypography.pocketBalance.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    decoration: InputDecoration(
                      labelText: widget.manualInvestmentOnly
                          ? 'Initial Value ($currencyCode)'
                          : 'Initial Balance ($currencyCode)',
                      hintText: currencyCode == 'USD' ? '0.00' : '0',
                      prefixText: currencyCode == 'USD' ? r'$ ' : 'Rp ',
                      helperText: currencyCode == 'USD'
                          ? 'Stored as exact integer cents — transactions adjust the live balance.'
                          : 'Stored as whole integer minor units — transactions adjust the live balance.',
                    ),
                    onSubmitted: (_) => _submit(groups, currencyCode),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.expense,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (_isEditing && widget.manualInvestmentOnly)
              TextButton(
                onPressed: _saving ? null : _deleteEditingPocket,
                style: TextButton.styleFrom(foregroundColor: colors.expense),
                child: const Text('Delete'),
              ),
            TextButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _saving ? null : () => _submit(groups, currencyCode),
              child: Text(
                _isEditing ? 'Save Changes' : 'Create Pocket',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ManageCategoriesDialog extends StatefulWidget {
  const _ManageCategoriesDialog();

  @override
  State<_ManageCategoriesDialog> createState() =>
      _ManageCategoriesDialogState();
}

class _ManageCategoriesDialogState extends State<_ManageCategoriesDialog> {
  final TextEditingController _nameController = TextEditingController();
  String _kind = CategoryKinds.expense;
  String _selectedIcon = kCategoryIconOptions.first.key;
  String _selectedColorHex = kCategoryColorSwatches.first.hex;
  CategoryRecord? _editing;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _resetForm() {
    setState(() {
      _editing = null;
      _nameController.clear();
      _selectedIcon = kCategoryIconOptions.first.key;
      _selectedColorHex = kCategoryColorSwatches.first.hex;
      _error = null;
    });
  }

  void _loadForEdit(CategoryRecord category) {
    setState(() {
      _editing = category;
      _kind = category.kind;
      _nameController.text = category.name;
      _selectedIcon = category.icon ?? kCategoryIconOptions.first.key;
      _selectedColorHex = category.colorHex ?? kCategoryColorSwatches.first.hex;
      _error = null;
    });
  }

  Future<void> _saveCategory() async {
    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a category name.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_editing != null) {
        await controller.categories.updateCategory(
          userId: userId,
          categoryId: _editing!.id,
          name: name,
          kind: _kind,
          icon: _selectedIcon,
          colorHex: _selectedColorHex,
        );
      } else {
        await controller.categories.createCategory(
          userId: userId,
          name: name,
          kind: _kind,
          icon: _selectedIcon,
          colorHex: _selectedColorHex,
        );
      }
      unawaited(controller.syncNow());
      if (mounted) {
        setState(() {
          _saving = false;
          _editing = null;
          _nameController.clear();
        });
      }
    } on KasaException catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.message;
        });
      }
    }
  }

  Future<void> _deleteCategory(CategoryRecord category) async {
    final colors = KasaColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete category?'),
        content: Text(
          '“${category.name}” will be removed from future quick-entry selections.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.expense,
              foregroundColor: colors.brandOnPrimary,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) return;

    try {
      await controller.categories.softDeleteCategory(
        userId: userId,
        categoryId: category.id,
      );
      if (_editing?.id == category.id) {
        _resetForm();
      }
      unawaited(controller.syncNow());
    } on KasaException catch (err) {
      if (mounted) {
        setState(() => _error = err.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final userId = controller.userId ?? '';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Manage Categories',
                          style: KasaTypography.sectionTitle.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Custom categories sync across all your devices.',
                          style: KasaTypography.timestamp.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SegmentedSwitch<String>(
                options: const [
                  SegmentedOption(
                    value: CategoryKinds.expense,
                    label: 'Expense',
                    icon: Icons.arrow_upward_rounded,
                  ),
                  SegmentedOption(
                    value: CategoryKinds.income,
                    label: 'Income',
                    icon: Icons.arrow_downward_rounded,
                  ),
                ],
                selected: _kind,
                onChanged: (value) {
                  setState(() {
                    _kind = value;
                    if (_editing != null && _editing!.kind != value) {
                      _editing = null;
                      _nameController.clear();
                    }
                    _error = null;
                  });
                },
              ),
              const SizedBox(height: 16),
              KasaCard(
                padding: const EdgeInsets.all(14),
                color: colors.surfaceSubtle,
                borderColor: colors.border,
                radius: KasaRadii.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: _editing != null
                                  ? 'Edit category name'
                                  : 'New $_kind category',
                              hintText: _kind == CategoryKinds.expense
                                  ? 'e.g. Dining, Transport'
                                  : 'e.g. Salary, Freelance',
                              errorText: _error,
                            ),
                            onSubmitted: (_) => _saveCategory(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_editing != null)
                          IconButton(
                            onPressed: _resetForm,
                            icon: const Icon(Icons.close_rounded),
                            tooltip: 'Cancel edit',
                          ),
                        FilledButton(
                          onPressed: _saving ? null : _saveCategory,
                          child: Text(_editing != null ? 'Save' : 'Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Icon',
                      style: KasaTypography.statusLabel.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final option in kCategoryIconOptions)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                setState(() => _selectedIcon = option.key),
                            child: Tooltip(
                              message: option.label,
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: _selectedIcon == option.key
                                      ? parseCategoryColorHex(
                                          _selectedColorHex,
                                          colors.brandAccent,
                                        ).withValues(alpha: 0.16)
                                      : colors.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: _selectedIcon == option.key
                                        ? parseCategoryColorHex(
                                            _selectedColorHex,
                                            colors.brandAccent,
                                          )
                                        : colors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Icon(
                                  option.icon,
                                  size: 18,
                                  color: _selectedIcon == option.key
                                      ? parseCategoryColorHex(
                                          _selectedColorHex,
                                          colors.brandAccent,
                                        )
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Color',
                      style: KasaTypography.statusLabel.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final swatch in kCategoryColorSwatches)
                          InkWell(
                            borderRadius: BorderRadius.circular(KasaRadii.pill),
                            onTap: () => setState(
                              () => _selectedColorHex = swatch.hex,
                            ),
                            child: Tooltip(
                              message: swatch.label,
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: swatch.color,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _selectedColorHex == swatch.hex
                                        ? colors.textPrimary
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: _selectedColorHex == swatch.hex
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: StreamBuilder<List<CategoryRecord>>(
                  stream: controller.categories
                      .watchCategories(userId, kind: _kind),
                  builder: (context, snapshot) {
                    final items = snapshot.data ?? const <CategoryRecord>[];
                    if (items.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.category_outlined,
                                size: 32,
                                color: colors.textMuted,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'No $_kind categories yet',
                                style: KasaTypography.rowTitle.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Kasa starts with zero default categories so you can build the exact list you need. Add your first one above.',
                                textAlign: TextAlign.center,
                                style: KasaTypography.timestamp.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: colors.border,
                      ),
                      itemBuilder: (context, index) {
                        final category = items[index];
                        final chipColor = parseCategoryColorHex(
                          category.colorHex,
                          _kind == CategoryKinds.income
                              ? colors.income
                              : colors.brandAccent,
                        );
                        return ListTile(
                          dense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          leading: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: chipColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              categoryIconData(category.icon),
                              size: 18,
                              color: chipColor,
                            ),
                          ),
                          title: Text(
                            category.name,
                            style: KasaTypography.rowTitle.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: colors.textSecondary,
                                ),
                                tooltip: 'Edit',
                                onPressed: () => _loadForEdit(category),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: colors.expense,
                                ),
                                tooltip: 'Delete',
                                onPressed: () => _deleteCategory(category),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
