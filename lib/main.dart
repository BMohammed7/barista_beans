import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'database/app_database.dart';

/// Starts Flutter, initializes Hive local storage, seeds starter menu data if empty,
/// and launches the Barista Bean app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await AppDatabase.instance.init();
  runApp(const BaristaBeanApp());
}

/// Converts a price in integer cents (like 550) into a dollar string ("$5.50").
String formatCents(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';

/// Formats a DateTime as a "YYYY-MM-DD" string for saving and date queries.
String formatIsoDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

/// Root widget that configures the Barista Bean coffee-shop color theme.
class BaristaBeanApp extends StatelessWidget {
  const BaristaBeanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Barista Bean',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5D3A1A),
          primary: const Color(0xFF5D3A1A),
          secondary: const Color(0xFFD98A3C),
          surface: const Color(0xFFFAF6F0),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

/// Top-level layout holding the app bar, active tab page, and bottom navigation bar.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // Index of the currently selected bottom navigation tab (0, 1, or 2)
  int _currentIndex = 0;
  // Incremented when data changes so tabs reload fresh data from Hive
  int _refreshTick = 0;

  /// Rebuilds the tab widgets with a new key so changes in one tab show up in others.
  void _notifyDataChanged() {
    setState(() {
      _refreshTick++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      OrderPlannerTab(
        key: ValueKey('planner_$_refreshTick'),
        onPlanSaved: _notifyDataChanged,
      ),
      PlansQueryTab(
        key: ValueKey('plans_$_refreshTick'),
        onPlansChanged: _notifyDataChanged,
      ),
      MenuManagerTab(
        key: ValueKey('menu_$_refreshTick'),
        onMenuChanged: _notifyDataChanged,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        title: Row(
          children: const [
            Icon(Icons.coffee),
            SizedBox(width: 10),
            Text('Barista Bean'),
          ],
        ),
      ),
      body: pages[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        // Switches between Plan Order, Plans & Query, and Menu CRUD tabs
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.shopping_bag_outlined),
            selectedIcon: Icon(Icons.shopping_bag),
            label: 'Plan Order',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Plans & Query',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu_outlined),
            selectedIcon: Icon(Icons.restaurant_menu),
            label: 'Menu CRUD',
          ),
        ],
      ),
    );
  }
}

/// Tab 1: Lets the user pick a date, set a daily budget, select items within budget,
/// and save a daily order plan.
class OrderPlannerTab extends StatefulWidget {
  final VoidCallback onPlanSaved;

  const OrderPlannerTab({super.key, required this.onPlanSaved});

  @override
  State<OrderPlannerTab> createState() => _OrderPlannerTabState();
}

class _OrderPlannerTabState extends State<OrderPlannerTab> {
  final TextEditingController _budgetController =
  TextEditingController(text: '20.00');
  DateTime _selectedDate = DateTime.now();
  List<FoodItem> _menuItems = [];
  final Set<int> _selectedItemIds = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadMenu();
  }

  @override
  void dispose() {
    _budgetController.dispose();
    super.dispose();
  }

  /// Fetches all menu items from Hive and drops any selected IDs that no longer exist.
  Future<void> _loadMenu() async {
    final items = await AppDatabase.instance.getAllFoodItems();
    if (!mounted) return;
    final validIds = items.map((e) => e.id).whereType<int>().toSet();
    setState(() {
      _menuItems = items;
      _selectedItemIds.removeWhere((id) => !validIds.contains(id));
      _loading = false;
    });
  }

  /// Reads the target daily budget text box and converts dollars into integer cents.
  int _targetBudgetCents() {
    final parsed = double.tryParse(_budgetController.text.trim());
    if (parsed == null || parsed <= 0) return 0;
    return (parsed * 100).round();
  }

  /// Calculates the combined price (in cents) of all currently checked items.
  int _currentTotalCents() {
    return _menuItems
        .where((item) => item.id != null && _selectedItemIds.contains(item.id))
        .fold<int>(0, (sum, item) => sum + item.priceCents);
  }

  /// Toggles an item while preventing the selected total from exceeding target budget.
  void _toggleItem(FoodItem item) {
    final id = item.id;
    if (id == null) return;

    if (_selectedItemIds.contains(id)) {
      setState(() => _selectedItemIds.remove(id));
      return;
    }

    final targetCents = _targetBudgetCents();
    if (targetCents <= 0) {
      _showSnack('Enter a valid target cost per day greater than \$0.00 first.');
      return;
    }

    final nextTotal = _currentTotalCents() + item.priceCents;
    if (nextTotal > targetCents) {
      _showSnack(
        'Cannot add ${item.name} (${formatCents(item.priceCents)}): '
            'total would be ${formatCents(nextTotal)}, exceeding target ${formatCents(targetCents)}.',
      );
      return;
    }

    setState(() => _selectedItemIds.add(id));
  }

  /// Opens a calendar dialog so the user can select the order plan date.
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2030, 12, 31),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  /// Validates the budget and selected items, saves the order plan to Hive,
  /// and notifies other tabs to refresh.
  Future<void> _saveOrderPlan() async {
    final targetCents = _targetBudgetCents();
    final selectedItems = _menuItems
        .where((item) => item.id != null && _selectedItemIds.contains(item.id))
        .toList();

    if (targetCents <= 0) {
      _showSnack('Please enter a valid positive target budget.');
      return;
    }
    if (selectedItems.isEmpty) {
      _showSnack('Select at least one food item to save an order plan.');
      return;
    }

    final totalCents = _currentTotalCents();
    if (totalCents > targetCents) {
      _showSnack('Selected items exceed target cost.');
      return;
    }

    await AppDatabase.instance.insertOrderPlan(
      planDate: formatIsoDate(_selectedDate),
      targetCents: targetCents,
      selectedItems: selectedItems,
    );

    if (!mounted) return;
    setState(() => _selectedItemIds.clear());
    _showSnack('Order plan saved for ${formatIsoDate(_selectedDate)}!');
    widget.onPlanSaved();
  }

  /// Displays a short message bar at the bottom of the screen.
  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final targetCents = _targetBudgetCents();
    final totalCents = _currentTotalCents();
    final remainingCents = targetCents - totalCents;

    return Column(
      children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _budgetController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Target Cost / Day (\$)',
                          prefixText: '\$ ',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today),
                      label: Text(formatIsoDate(_selectedDate)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Selected: ${formatCents(totalCents)}'),
                    Text(
                      'Remaining: ${formatCents(remainingCents)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: remainingCents < 0
                            ? Colors.red
                            : Colors.green.shade800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _menuItems.length,
            itemBuilder: (context, index) {
              final item = _menuItems[index];
              final isSelected =
                  item.id != null && _selectedItemIds.contains(item.id);
              return CheckboxListTile(
                value: isSelected,
                onChanged: (_) => _toggleItem(item),
                title: Text(item.name),
                subtitle: Text(item.category),
                secondary: Text(
                  formatCents(item.priceCents),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              );
            },
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saveOrderPlan,
                icon: const Icon(Icons.save),
                label: Text('Save Order Plan (${formatCents(totalCents)})'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Tab 2: Lets the user query saved order plans by date, view all plans sorted
/// descending by date, and edit or delete saved plans.
class PlansQueryTab extends StatefulWidget {
  final VoidCallback onPlansChanged;

  const PlansQueryTab({super.key, required this.onPlansChanged});

  @override
  State<PlansQueryTab> createState() => _PlansQueryTabState();
}

class _PlansQueryTabState extends State<PlansQueryTab> {
  DateTime _queryDate = DateTime.now();
  List<OrderPlan> _queriedPlans = [];
  List<OrderPlan> _allPlansDesc = [];
  bool _hasQueried = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshPlans();
  }

  /// Reloads all order plans sorted by date descending and refreshes any active date query.
  Future<void> _refreshPlans() async {
    final allPlans = await AppDatabase.instance.getAllOrderPlansDesc();
    List<OrderPlan> matching = [];
    if (_hasQueried) {
      matching = await AppDatabase.instance
          .getOrderPlansByDate(formatIsoDate(_queryDate));
    }
    if (!mounted) return;
    setState(() {
      _allPlansDesc = allPlans;
      _queriedPlans = matching;
      _loading = false;
    });
  }

  /// Queries Hive for order plans matching the selected date and shows the results.
  Future<void> _runDateQuery() async {
    final iso = formatIsoDate(_queryDate);
    final results = await AppDatabase.instance.getOrderPlansByDate(iso);
    if (!mounted) return;
    setState(() {
      _hasQueried = true;
      _queriedPlans = results;
    });
  }

  /// Opens a date picker for the query filter and immediately runs the lookup.
  Future<void> _pickQueryDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _queryDate,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2030, 12, 31),
    );
    if (picked != null) {
      setState(() => _queryDate = picked);
      await _runDateQuery();
    }
  }

  /// Opens a dialog to edit a saved order plan's target budget, date, and items.
  Future<void> _editPlanDialog(OrderPlan plan) async {
    if (plan.id == null) return;
    final menuItems = await AppDatabase.instance.getAllFoodItems();
    if (!mounted) return;

    DateTime editDate = DateTime.tryParse(plan.planDate) ?? DateTime.now();
    final budgetCtrl = TextEditingController(
      text: (plan.targetCents / 100).toStringAsFixed(2),
    );
    final chosenIds = plan.items.map((e) => e.id).whereType<int>().toSet();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final targetCents =
            (((double.tryParse(budgetCtrl.text.trim()) ?? 0) * 100)).round();
            final selectedList = menuItems
                .where((m) => m.id != null && chosenIds.contains(m.id))
                .toList();
            final totalCents =
            selectedList.fold<int>(0, (s, m) => s + m.priceCents);

            return AlertDialog(
              title: const Text('Update Order Plan'),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: budgetCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                        const InputDecoration(labelText: 'Target Cost (\$)'),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Date: ${formatIsoDate(editDate)}'),
                          TextButton(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: editDate,
                                firstDate: DateTime(2024, 1, 1),
                                lastDate: DateTime(2030, 12, 31),
                              );
                              if (d != null) setDialogState(() => editDate = d);
                            },
                            child: const Text('Change'),
                          ),
                        ],
                      ),
                      Text(
                          'Total: ${formatCents(totalCents)} / ${formatCents(targetCents)}'),
                      const Divider(),
                      ...menuItems.map((item) {
                        final id = item.id;
                        if (id == null) return const SizedBox.shrink();
                        final checked = chosenIds.contains(id);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          title: Text(
                              '${item.name} (${formatCents(item.priceCents)})'),
                          onChanged: (val) {
                            if (val == true) {
                              if (totalCents + item.priceCents > targetCents) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Exceeds target cost!')),
                                );
                                return;
                              }
                              setDialogState(() => chosenIds.add(id));
                            } else {
                              setDialogState(() => chosenIds.remove(id));
                            }
                          },
                        );
                      }),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    if (targetCents <= 0 ||
                        totalCents > targetCents ||
                        selectedList.isEmpty) {
                      return;
                    }
                    await AppDatabase.instance.updateOrderPlan(
                      planId: plan.id!,
                      planDate: formatIsoDate(editDate),
                      targetCents: targetCents,
                      selectedItems: selectedList,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _refreshPlans();
                    widget.onPlansChanged();
                  },
                  child: const Text('Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Deletes a saved order plan from Hive and refreshes the displayed lists.
  Future<void> _deletePlan(OrderPlan plan) async {
    if (plan.id == null) return;
    await AppDatabase.instance.deleteOrderPlan(plan.id!);
    await _refreshPlans();
    widget.onPlansChanged();
  }

  /// Builds a card showing an order plan's date, total, budget target, items, and edit/delete buttons.
  Widget _buildPlanCard(OrderPlan plan) {
    final names = plan.items
        .map((e) => '${e.name} (${formatCents(e.priceCents)})')
        .join(', ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        title: Text(
            '${plan.planDate}  •  Total: ${formatCents(plan.totalCents)}'),
        subtitle: Text('Target: ${formatCents(plan.targetCents)}\nItems: $names'),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit Plan',
              onPressed: () => _editPlanDialog(plan),
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: 'Delete Plan',
              onPressed: () => _deletePlan(plan),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Query Order Plan by Date',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickQueryDate,
                      icon: const Icon(Icons.event),
                      label: Text(formatIsoDate(_queryDate)),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _runDateQuery,
                      child: const Text('Search Date'),
                    ),
                  ],
                ),
                if (_hasQueried) ...[
                  const SizedBox(height: 10),
                  if (_queriedPlans.isEmpty)
                    Text('No order plan found for ${formatIsoDate(_queryDate)}.')
                  else
                    ..._queriedPlans.map(_buildPlanCard),
                ],
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Text(
            'All Order Plans (Date Descending)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        if (_allPlansDesc.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No saved order plans yet.'),
          )
        else
          ..._allPlansDesc.map(_buildPlanCard),
      ],
    );
  }
}

/// Tab 3: Provides full CRUD (add, view, update, delete) for Barista Bean menu items.
class MenuManagerTab extends StatefulWidget {
  final VoidCallback onMenuChanged;

  const MenuManagerTab({super.key, required this.onMenuChanged});

  @override
  State<MenuManagerTab> createState() => _MenuManagerTabState();
}

class _MenuManagerTabState extends State<MenuManagerTab> {
  List<FoodItem> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  /// Loads all menu items from Hive and updates the list state.
  Future<void> _loadItems() async {
    final data = await AppDatabase.instance.getAllFoodItems();
    if (!mounted) return;
    setState(() {
      _items = data;
      _loading = false;
    });
  }

  /// Opens a dialog to create a new food item or update an existing one in Hive.
  Future<void> _openItemDialog({FoodItem? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final categoryCtrl =
    TextEditingController(text: existing?.category ?? 'Coffee');
    final priceCtrl = TextEditingController(
      text: existing != null
          ? (existing.priceCents / 100).toStringAsFixed(2)
          : '',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(existing == null ? 'Add Food Item' : 'Update Food Item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Item Name'),
              ),
              TextField(
                controller: categoryCtrl,
                decoration: const InputDecoration(labelText: 'Category'),
              ),
              TextField(
                controller: priceCtrl,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Price (\$)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final category = categoryCtrl.text.trim().isEmpty
                    ? 'General'
                    : categoryCtrl.text.trim();
                final priceDouble = double.tryParse(priceCtrl.text.trim());
                if (name.isEmpty || priceDouble == null || priceDouble <= 0) {
                  return;
                }
                final priceCents = (priceDouble * 100).round();

                if (existing == null) {
                  await AppDatabase.instance.insertFoodItem(
                    FoodItem(
                        name: name, category: category, priceCents: priceCents),
                  );
                } else {
                  await AppDatabase.instance.updateFoodItem(
                    FoodItem(
                      id: existing.id,
                      name: name,
                      category: category,
                      priceCents: priceCents,
                    ),
                  );
                }

                if (ctx.mounted) Navigator.pop(ctx);
                await _loadItems();
                widget.onMenuChanged();
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Deletes a food item from Hive and notifies other tabs so their lists stay in sync.
  Future<void> _deleteItem(FoodItem item) async {
    if (item.id == null) return;
    await AppDatabase.instance.deleteFoodItem(item.id!);
    await _loadItems();
    widget.onMenuChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openItemDialog(),
        icon: const Icon(Icons.add),
        label: const Text('Add Item'),
      ),
      body: ListView.separated(
        itemCount: _items.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = _items[index];
          return ListTile(
            title: Text(item.name),
            subtitle: Text('${item.category}  •  ${formatCents(item.priceCents)}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit),
                  tooltip: 'Edit Item',
                  onPressed: () => _openItemDialog(existing: item),
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  tooltip: 'Delete Item',
                  onPressed: () => _deleteItem(item),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}