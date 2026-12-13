import 'package:flutter/foundation.dart';

/// A catalog product in `buggy_shop`.
final class Product {
  /// Creates a [Product].
  const Product({
    required this.id,
    required this.name,
    required this.priceCents,
    required this.description,
  });

  /// Unique product identifier.
  final String id;

  /// Display title.
  final String name;

  /// Price in US cents.
  final int priceCents;

  /// Short product summary.
  final String description;

  /// Formatted USD price string.
  String get formattedPrice => '\$${(priceCents / 100).toStringAsFixed(2)}';
}

/// Shared cart and order state for `buggy_shop`.
final class ShopState extends ChangeNotifier {
  /// Available catalog items.
  static const List<Product> catalog = <Product>[
    Product(
      id: 'kestrel-hoodie',
      name: 'Kestrel Windhover Hoodie',
      priceCents: 6800,
      description: 'Heavyweight cotton fleece built for late-night QA runs.',
    ),
    Product(
      id: 'dart-mug',
      name: 'Null-Safe Coffee Mug',
      priceCents: 2200,
      description: 'Guaranteed non-null ceramic mug (12 oz).',
    ),
    Product(
      id: 'flutter-cap',
      name: '60 FPS Runner Cap',
      priceCents: 3400,
      description: 'Breathable panel cap with zero jank.',
    ),
  ];

  final List<Product> _cart = <Product>[];
  int _orderCount = 0;
  String _lastShippingAddress = '';

  /// Current items in the cart.
  List<Product> get cart => List<Product>.unmodifiable(_cart);

  /// Total number of orders created in this session (exposes B4 on double-tap).
  int get orderCount => _orderCount;

  /// Shipping address used on the latest order.
  String get lastShippingAddress => _lastShippingAddress;

  /// Total cart price in cents.
  int get totalCents =>
      _cart.fold<int>(0, (int sum, Product item) => sum + item.priceCents);

  /// Formatted total price string.
  String get formattedTotal => '\$${(totalCents / 100).toStringAsFixed(2)}';

  /// Looks up a product by [id].
  Product findProduct(String id) => catalog.firstWhere(
    (Product p) => p.id == id,
    orElse: () => catalog.first,
  );

  /// Adds [product] to the cart.
  void addToCart(Product product) {
    _cart.add(product);
    notifyListeners();
  }

  /// Submits an order without clearing the cart (seeded B5) or debouncing (B4).
  Future<void> submitOrder({required String address}) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (address.trim().isEmpty) {
      // Seeded Bug B3: uncaught async exception when shipping address is empty.
      throw StateError('Shipping address cannot be empty during payment.');
    }
    _orderCount += 1;
    _lastShippingAddress = address.trim();
    notifyListeners();
  }
}
