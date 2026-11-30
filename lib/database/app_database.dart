import 'package:hive_flutter/hive_flutter.dart';

/// Stores a single menu item (coffee, tea, breakfast, lunch, or pastry).
/// Price is stored in integer cents (for example, 350 = $3.50) to avoid decimal rounding errors[cite: 13].
class FoodItem {
  final int? id;
  final String name;
  final String category;
  final int priceCents;

  FoodItem({
    this.id,
    required this.name,
    required this.category,
    required this.priceCents,
  });

  /// Converts a FoodItem into a map so Hive can save it[cite: 13].
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'category': category,
    'price_cents': priceCents,
  };

  /// Recreates a FoodItem object from a map stored in Hive[cite: 13].
  factory FoodItem.fromMap(Map<dynamic, dynamic> map) => FoodItem(
    id: map['id'] as int?,
    name: map['name'] as String,
    category: map['category'] as String,
    priceCents: map['price_cents'] as int,
  );
}

/// Stores a saved daily order plan, its date, target budget, total cost, and chosen items[cite: 13].
class OrderPlan {
  final int? id;
  final String planDate;
  final int targetCents;
  final int totalCents;
  final List<FoodItem> items;

  OrderPlan({
    this.id,
    required this.planDate,
    required this.targetCents,
    required this.totalCents,
    this.items = const [],
  });
}

/// Handles opening Hive boxes and performing read/write/update/delete operations[cite: 13].
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  late Box _foodBox;
  late Box _planBox;

  /// Opens the food_items and order_plans Hive boxes and seeds 22 items on first run[cite: 13].
  Future<void> init() async {
    _foodBox = await Hive.openBox('food_items');
    _planBox = await Hive.openBox('order_plans');

    if (_foodBox.isEmpty) {
      await _seedMenuItems();
    }
  }

  /// Adds 22 starter Barista Bean items when the menu box is empty[cite: 13].
  Future<void> _seedMenuItems() async {
    final seedMenu = [
      ('House Espresso', 'Coffee', 350),
      ('Cortado', 'Coffee', 425),
      ('Oat Cortado', 'Coffee', 475),
      ('Vanilla Latte', 'Coffee', 550),
      ('Caramel Macchiato', 'Coffee', 575),
      ('Cold Brew Reserve', 'Coffee', 525),
      ('Matcha Cloud Latte', 'Tea', 595),
      ('Spiced Chai Latte', 'Tea', 525),
      ('Earl Grey Fog', 'Tea', 495),
      ('Hibiscus Iced Tea', 'Tea', 450),
      ('Sourdough Avocado Toast', 'Breakfast', 1150),
      ('Brioche Egg Croissant', 'Breakfast', 975),
      ('Greek Yogurt Parfait', 'Breakfast', 795),
      ('Steel-Cut Berry Oats', 'Breakfast', 750),
      ('Roasted Turkey Panini', 'Lunch', 1295),
      ('Caprese Ciabatta Melt', 'Lunch', 1195),
      ('Harvest Grain Bowl', 'Lunch', 1350),
      ('Tomato Basil Soup', 'Lunch', 695),
      ('Almond Croissant', 'Pastry', 550),
      ('Cardamom Morning Bun', 'Pastry', 525),
      ('Double Choc Cookie', 'Pastry', 425),
      ('Lemon Olive Oil Cake', 'Pastry', 595),
    ];

    for (final (name, category, priceCents) in seedMenu) {
      final key = await _foodBox.add({});
      await _foodBox.put(key, {
        'id': key,
        'name': name,
        'category': category,
        'price_cents': priceCents,
      });
    }
  }

  /// Returns all menu items sorted by category and then by item name[cite: 13].
  Future<List<FoodItem>> getAllFoodItems() async {
    final items = _foodBox.values
        .map((e) => FoodItem.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();
    items.sort((a, b) {
      final cat = a.category.compareTo(b.category);
      return cat != 0 ? cat : a.name.compareTo(b.name);
    });
    return items;
  }

  /// Inserts a new food item and stores its generated key as its id[cite: 13].
  Future<int> insertFoodItem(FoodItem item) async {
    final key = await _foodBox.add({});
    await _foodBox.put(key, {
      'id': key,
      'name': item.name,
      'category': item.category,
      'price_cents': item.priceCents,
    });
    return key;
  }

  /// Updates an existing food item in Hive[cite: 13].
  Future<void> updateFoodItem(FoodItem item) async {
    if (item.id == null) return;
    await _foodBox.put(item.id, item.toMap());
  }

  /// Deletes a food item by its id[cite: 13].
  Future<void> deleteFoodItem(int id) async {
    await _foodBox.delete(id);
  }

  /// Saves a new order plan for a date, budget target, and selected items[cite: 13].
  Future<int> insertOrderPlan({
    required String planDate,
    required int targetCents,
    required List<FoodItem> selectedItems,
  }) async {
    final totalCents =
    selectedItems.fold<int>(0, (sum, item) => sum + item.priceCents);
    final key = await _planBox.add({});
    await _planBox.put(key, {
      'id': key,
      'plan_date': planDate,
      'target_cents': targetCents,
      'total_cents': totalCents,
      'items': selectedItems.map((e) => e.toMap()).toList(),
    });
    return key;
  }

  /// Updates an existing saved order plan's date, budget target, and items[cite: 13].
  Future<void> updateOrderPlan({
    required int planId,
    required String planDate,
    required int targetCents,
    required List<FoodItem> selectedItems,
  }) async {
    final totalCents =
    selectedItems.fold<int>(0, (sum, item) => sum + item.priceCents);
    await _planBox.put(planId, {
      'id': planId,
      'plan_date': planDate,
      'target_cents': targetCents,
      'total_cents': totalCents,
      'items': selectedItems.map((e) => e.toMap()).toList(),
    });
  }

  /// Deletes a saved order plan by its id[cite: 13].
  Future<void> deleteOrderPlan(int planId) async {
    await _planBox.delete(planId);
  }

  /// Converts a raw Hive map into an OrderPlan object with its items[cite: 13].
  OrderPlan _planFromMap(Map<dynamic, dynamic> map) {
    final rawItems = (map['items'] as List<dynamic>? ?? []);
    final items = rawItems
        .map((e) => FoodItem.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();

    return OrderPlan(
      id: map['id'] as int?,
      planDate: map['plan_date'] as String,
      targetCents: map['target_cents'] as int,
      totalCents: map['total_cents'] as int,
      items: items,
    );
  }

  /// Finds saved order plans matching a specific date (YYYY-MM-DD)[cite: 13].
  Future<List<OrderPlan>> getOrderPlansByDate(String planDate) async {
    final matches = _planBox.values
        .map((e) => _planFromMap(Map<dynamic, dynamic>.from(e as Map)))
        .where((p) => p.planDate == planDate)
        .toList();
    matches.sort((a, b) => (b.id ?? 0).compareTo(a.id ?? 0));
    return matches;
  }

  /// Returns all saved order plans sorted from newest date to oldest date[cite: 13].
  Future<List<OrderPlan>> getAllOrderPlansDesc() async {
    final all = _planBox.values
        .map((e) => _planFromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();
    all.sort((a, b) {
      final dateCmp = b.planDate.compareTo(a.planDate);
      return dateCmp != 0 ? dateCmp : (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return all;
  }
}