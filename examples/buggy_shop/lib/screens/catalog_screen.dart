import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../state/shop_state.dart';

/// Displays the product catalog and cart entry point.
class CatalogScreen extends StatelessWidget {
  /// Creates a [CatalogScreen].
  const CatalogScreen({required this.shopState, super.key});

  /// Shared shop state.
  final ShopState shopState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: shopState,
      builder: (BuildContext context, Widget? child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Buggy Shop'),
            actions: <Widget>[
              TextButton.icon(
                key: const ValueKey<String>('cart_button'),
                onPressed: () => context.push('/checkout'),
                icon: const Icon(Icons.shopping_bag_outlined),
                label: Text('Cart (${shopState.cart.length})'),
              ),
            ],
          ),
          body: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: ShopState.catalog.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (BuildContext context, int index) {
              final product = ShopState.catalog[index];
              return _ProductCard(
                product: product,
                onTap: () => context.push('/product/${product.id}'),
              );
            },
          ),
        );
      },
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.onTap});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        key: ValueKey<String>('product_${product.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(product.name, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(product.description, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                product.formattedPrice,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
