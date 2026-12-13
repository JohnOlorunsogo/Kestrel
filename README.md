# Kestrel

**An independent, adversarial QA engineer for Flutter apps.**

Kestrel interacts with a running Flutter app on an iOS Simulator or Android Emulator like a human tester while simultaneously reading runtime signals from inside the Dart VM (layout overflows, uncaught sync/async exceptions, widget source locations, and unresponsive controls). It outputs structured bug reports (`report.json` and `repro-prompt.md`) ready to hand straight back to any coding agent.

## Packages

- [`packages/kestrel_protocol`](packages/kestrel_protocol) — Pure-Dart shared data contracts and VM service extension constants.
- [`packages/kestrel_probe`](packages/kestrel_probe) — Lightweight debug/profile Flutter package (`KestrelProbe.install()`) exposing interactive element geometry, gesture/text injection, idle detection, and error capture.
- [`packages/kestrel`](packages/kestrel) — Dart CLI (`kestrel doctor`, `kestrel snapshot`, `kestrel verify`) orchestrating perception, OpenAI-compatible VLM reasoning (including local LM Studio models like Gemma 4 / Qwen 3.6), deterministic defect detection, and reporting.
- [`examples/buggy_shop`](examples/buggy_shop) — Sample Flutter store app with 6 documented seeded bugs used to verify Kestrel end to end.

## Architecture

See [docs/blueprint.md](docs/blueprint.md) for the full architecture, positioning, and phased roadmap.

## Quick Start

```bash
dart pub get
dart run packages/kestrel/bin/kestrel.dart doctor
```

Configure your OpenAI-compatible endpoint (defaults to LM Studio at `http://localhost:1234/v1`) in `kestrel.yaml` or via CLI flags.

## License

MIT — see [LICENSE](LICENSE).
