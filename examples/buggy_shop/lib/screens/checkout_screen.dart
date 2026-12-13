import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../state/shop_state.dart';

/// Checkout screen containing seeded bugs B1, B2, B3, and B4.
class CheckoutScreen extends StatefulWidget {
  /// Creates a [CheckoutScreen].
  const CheckoutScreen({required this.shopState, super.key});

  /// Shared shop state.
  final ShopState shopState;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final TextEditingController _promoController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();

  @override
  void dispose() {
    _promoController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _handlePay() {
    // Seeded Bugs B3 & B4: unguarded async call (throws on empty address)
    // and no in-flight lock (double-tapping creates duplicate orders).
    widget.shopState.submitOrder(address: _addressController.text).then((_) {
      if (mounted) {
        context.push('/confirmation');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.shopState,
      builder: (BuildContext context, Widget? child) {
        final items = widget.shopState.cart;
        return Scaffold(
          appBar: AppBar(title: const Text('Checkout')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              const _PromoBanner(),
              const SizedBox(height: 16),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Your cart is empty.'),
                )
              else
                ...items.map(
                  (Product item) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.name),
                    trailing: Text(item.formattedPrice),
                  ),
                ),
              const Divider(height: 24),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('promo_field'),
                      controller: _promoController,
                      decoration: const InputDecoration(
                        labelText: 'Promo code',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const ValueKey<String>('apply_promo_button'),
                    // Seeded Bug B2: dead control with no-op callback.
                    onPressed: () {},
                    child: const Text('Apply promo'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey<String>('address_field'),
                controller: _addressController,
                decoration: const InputDecoration(
                  labelText: 'Shipping address',
                  hintText: '123 Falcon Way',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey<String>('pay_button'),
                onPressed: _handlePay,
                child: Text('Pay ${widget.shopState.formattedTotal}'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PromoBanner extends StatelessWidget {
  const _PromoBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      // Seeded Bug B1: unexpanded long text in Row triggers RenderFlex overflow.
      child: const Row(
        children: <Widget>[
          Icon(Icons.local_offer_outlined),
          SizedBox(width: 8),
          Text(
            'LIMITED TIME OFFER: Use code KESTREL20 at checkout for 20% off '
            'all windhover gear and express shipping worldwide!',
          ),
        ],
      ),
    );
  }
}
