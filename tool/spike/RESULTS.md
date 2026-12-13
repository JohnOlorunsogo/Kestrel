# Kestrel Live De-Risking Spike Results

- **Date:** 2026-12-13
- **Device:** iOS Simulator — iPhone 18 Pro Max (`CB6BAD25-6F37-4FF9-9EAA-15BF349ABBDC`, `440.0x956.0 @ 3.0x`)
- **Flutter SDK:** 3.47.8 (Dart 3.13.7)
- **Local LLM:** LM Studio (`http://localhost:1234/v1`) running `google/gemma-4-12b`
- **Target App:** `examples/buggy_shop`

## Pass/Fail Summary

| Check | Result | Measured Evidence |
| :--- | :--- | :--- |
| **S1** VM Service attach + error capture | **PASS** | Attached to `ws://127.0.0.1:<port>/.../ws`, enabled `structuredErrors`, captured both B1 (`RenderFlex overflowed by 473 pixels` @ `lib/screens/checkout_screen.dart:123:20`) and B3 (`Bad state: Shipping address cannot be empty` @ `package:buggy_shop/state/shop_state.dart:90:7`). |
| **S2** In-app interactive element extraction | **PASS** | Extracted all interactive controls on Catalog (4), Product (2), and Checkout (5), with accurate `ElementKind`, labels, keys, and occlusion filtering. |
| **S3** SoM bounding-box alignment | **PASS** | Visually verified `01-catalog-som.png` and `03-checkout-som.png` at `3.0x` DPR: all numbered boxes align pixel-accurately with cards, text fields, and buttons. |
| **S4** In-app tap & Unicode text injection | **PASS** | Synthetic tap navigated Catalog → Product → Checkout; `enterText` injected `🦅 KESTREL20` directly into the `TextField` and updated `visibleText`. |
| **S5** End-to-end VLM round-trip (`kestrel verify`) | **PASS** | 10/10 valid JSON decisions (0 parse failures), 14,163 total tokens (~1,416 tokens/step), ~25.7s/step on local `gemma-4-12b`. Deterministically caught B1 & B3 and autonomously discovered B5 (`Cart (1)` persisting after checkout). |

## Refinements Triggered by Spike

1. `ErrorTap` now scans full `details.toString()` so `RenderFlex overflow` alerts attach the exact widget source line (`lib/screens/checkout_screen.dart:123:20`) directly.
2. `RuntimeMonitor` deduplicates the follow-up `Flutter.Error` `"The following assertion was thrown during layout:"` when a `renderFlexOverflow` alert was already recorded in the same step window.
