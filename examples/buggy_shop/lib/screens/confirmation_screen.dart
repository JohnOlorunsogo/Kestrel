import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../state/shop_state.dart';

/// Order confirmation screen exposing B4 (order count) and B5 (stale cart on back).
class ConfirmationScreen extends StatelessWidget {
  /// Creates a [ConfirmationScreen].
  const ConfirmationScreen({required this.shopState, super.key});

  /// Shared shop state.
  final ShopState shopState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Order Confirmed')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(
              Icons.check_circle_outline,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Thank you for your order!',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'Orders created this session: ${shopState.orderCount}',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Shipping to: ${shopState.lastShippingAddress}',
              textAlign: TextAlign.center,
            ),
            const Spacer(),
            FilledButton(
              key: const ValueKey<String>('continue_shopping_button'),
              onPressed: () => context.go('/'),
              child: const Text('Continue Shopping'),
            ),
          ],
        ),
      ),
    );
  }
}
