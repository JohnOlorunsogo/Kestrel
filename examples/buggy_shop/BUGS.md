# Seeded Bugs in `buggy_shop`

This document is the ground-truth scoring key for verifying Kestrel end to end.

| ID | Screen | Seeded Bug | Expected Detector |
| :--- | :--- | :--- | :--- |
| **B1** | Checkout (`/checkout`) | Promo banner `Row` contains unexpanded long text and triggers a horizontal `RenderFlex overflowed` error. | Deterministic runtime monitor (`renderFlexOverflow` + source line) |
| **B2** | Checkout (`/checkout`) | "Apply promo" button has an empty `onPressed` callback and causes zero UI state change. | Deterministic dead-control detector (and VLM observation) |
| **B3** | Checkout (`/checkout`) | Tapping "Pay" with an empty shipping address throws an uncaught async `StateError` inside a `Future`. | Deterministic runtime monitor (`uncaughtAsyncError` via `kestrel.error`) |
| **B4** | Checkout (`/checkout`) | "Pay" button is not debounced or disabled during submission; rapid double-tap creates 2 orders (shown on Confirmation). | Adversarial VLM finding |
| **B5** | Confirmation (`/confirmation`) | Navigating back from Confirmation returns to Checkout with the stale, still-full cart instead of an empty cart or catalog. | Adversarial VLM finding |
| **B6** | Product (`/product/:id`) | A delayed 400 ms stock check calls `setState()` without checking `mounted`; popping back quickly triggers `setState() called after dispose()`. | Deterministic runtime monitor (`lifecycleError`) |
