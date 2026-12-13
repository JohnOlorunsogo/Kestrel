import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../state/shop_state.dart';

/// Displays product details and adds the item to the cart.
class ProductScreen extends StatefulWidget {
  /// Creates a [ProductScreen].
  const ProductScreen({
    required this.productId,
    required this.shopState,
    super.key,
  });

  /// Identifier of the selected product.
  final String productId;

  /// Shared shop state.
  final ShopState shopState;

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  String _stockStatus = 'Checking live inventory...';

  @override
  void initState() {
    super.initState();
    // Seeded Bug B6: missing `if (!mounted) return;` before setState().
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      setState(() {
        _stockStatus = 'In stock — ships within 24 hours';
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.shopState.findProduct(widget.productId);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(product.name)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(product.name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              product.formattedPrice,
              style: theme.textTheme.titleLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(product.description, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 12),
            Text(_stockStatus, style: theme.textTheme.bodyMedium),
            const Spacer(),
            FilledButton(
              key: const ValueKey<String>('add_to_cart_button'),
              onPressed: () {
                widget.shopState.addToCart(product);
                context.push('/checkout');
              },
              child: const Text('Add to Cart & Checkout'),
            ),
          ],
        ),
      ),
    );
  }
}
