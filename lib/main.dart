import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'database/app_database.dart';

/// Initializes Flutter bindings, opens Hive storage, seeds data if needed, and runs the app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await AppDatabase.instance.init();
  runApp(const BaristaBeanApp());
}

/// Applies the Barista Bean coffee-shop theme across the application.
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
          seedColor: const Color(0xFF4E2A0F),
          surface: const Color(0xFFFAF6F0),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

/// Main screen container with bottom tab navigation.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // Tracks which bottom tab (0 = Plan Order, 1 = Plans & Query, 2 = Menu CRUD) is active
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      const OrderPlannerTab(),
      const PlansQueryTab(),
      const Center(child: Text('Menu CRUD tab coming next')),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Barista Bean'),
        backgroundColor: const Color(0xFF4E2A0F),
        foregroundColor: Colors.white,
      ),
      body: tabs[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        // Switches the active tab when the user taps a bottom navigation icon
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.shopping_bag_outlined),
            label: 'Plan Order',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Plans & Query',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu_outlined),
            label: 'Menu CRUD',
          ),
        ],
      ),
    );
  }
}

/// Tab 1: Lets the user pick a date, set a daily budget target, pick menu items without going over budget, and save a plan.
class OrderPlannerTab extends StatefulWidget {
  const OrderPlannerTab({super.key});

  @override
  State<OrderPlannerTab> createState() => _OrderPlannerTabState();
}

class _OrderPlannerTabState extends State<OrderPlannerTab> {
  final TextEditingController _budgetCtrl = TextEditingController(text: '20.00');
  DateTime _selectedDate = DateTime.now();
  List<FoodItem> _menu = [];
  final Set<int> _selectedIds = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadMenu();
  }

  @override
  void dispose() {
    _budgetCtrl.dispose();
    super.dispose();
  }

  /// Loads all menu items from Hive and refreshes the screen.
  Future<void> _loadMenu() async {
    final items = await AppDatabase.instance.getAllFoodItems();
    if (!mounted) return;
    setState(() {
      _menu = items;
      _loading = false;
    });
  }

  /// Converts the dollar budget text box into integer cents (defaults to $20.00 if blank/invalid).
  int get _targetCents {
    final parsed = double.tryParse(_budgetCtrl.text.trim());
    if (parsed == null || parsed < 0) return 2000;
    return (parsed * 100).round();
  }

  /// Adds up the price in cents of all currently checked menu items.
  int get _selectedTotalCents {
    return _menu
        .where((item) => item.id != null && _selectedIds.contains(item.id))
        .fold<int>(0, (sum, item) => sum + item.priceCents);
  }

  /// Formats integer cents into a readable dollar string like "$17.70".
  String _fmtCents(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';

  /// Formats a DateTime into "YYYY-MM-DD" for consistent saving and date lookup.
  String _fmtDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  /// Opens a calendar date picker so the user can choose which day this order plan is for.
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  /// Checks or unchecks an item, blocking selection if adding it would exceed the daily budget target.
  void _toggleItem(FoodItem item) {
    final id = item.id;
    if (id == null) return;

    if (_selectedIds.contains(id)) {
      setState(() => _selectedIds.remove(id));
      return;
    }

    final nextTotal = _selectedTotalCents + item.priceCents;
    if (nextTotal > _targetCents) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cannot add ${item.name} (${_fmtCents(item.priceCents)}): '
                'total would be ${_fmtCents(nextTotal)}, exceeding target ${_fmtCents(_targetCents)}.',
          ),
        ),
      );
      return;
    }

    setState(() => _selectedIds.add(id));
  }

  /// Saves the selected items and target budget as an order plan for the chosen date.
  Future<void> _savePlan() async {
    final chosen = _menu
        .where((item) => item.id != null && _selectedIds.contains(item.id))
        .toList();
    if (chosen.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one item before saving.')),
      );
      return;
    }

    final dateStr = _fmtDate(_selectedDate);
    await AppDatabase.instance.insertOrderPlan(
      planDate: dateStr,
      targetCents: _targetCents,
      selectedItems: chosen,
    );

    if (!mounted) return;
    setState(() => _selectedIds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Order plan saved for $dateStr!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final remainingCents = _targetCents - _selectedTotalCents;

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
                        controller: _budgetCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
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
                      label: Text(_fmtDate(_selectedDate)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Selected: ${_fmtCents(_selectedTotalCents)}'),
                    Text(
                      'Remaining: ${_fmtCents(remainingCents)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: remainingCents < 0 ? Colors.red : Colors.green[800],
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
            itemCount: _menu.length,
            itemBuilder: (context, index) {
              final item = _menu[index];
              final checked = item.id != null && _selectedIds.contains(item.id);
              return CheckboxListTile(
                value: checked,
                onChanged: (_) => _toggleItem(item),
                title: Text(item.name),
                subtitle: Text(item.category),
                secondary: Text(_fmtCents(item.priceCents)),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _savePlan,
              icon: const Icon(Icons.save),
              label: Text('Save Order Plan (${_fmtCents(_selectedTotalCents)})'),
            ),
          ),
        ),
      ],
    );
  }
}