# Kestrel: Independent Adversarial QA Agent for Flutter

> **Tagline:** *An independent QA engineer that actively tries to break your Flutter app—and hands your coding agent a reproducible bug report.*

---

## 1. Project Identity & Positioning

### Name: **Kestrel**
*   **Why it fits:** A kestrel windhovers steadily while scanning the ground below with extraordinary visual acuity, including ultraviolet trails invisible to the naked eye.
*   **The metaphor:** Visual perception of the rendered UI combined with runtime signals from the Dart VM (layout overflows, uncaught sync/async exceptions, widget source locations, and dead controls).
*   **Developer ergonomics:** `kestrel doctor`, `kestrel snapshot`, `kestrel verify`, `kestrel mcp`, `kestrel export`.

### Competitive Landscape & Differentiation

Giving an AI coding agent "eyes and hands" inside a running Flutter app is already well-served by existing tools. Kestrel is explicitly **not** another general-purpose UI driver:

| Tool | What it does | What Kestrel adds |
| :--- | :--- | :--- |
| **Marionette MCP** (`marionette_flutter`) | Lets a coding agent inspect interactive elements, tap, type, scroll, take screenshots, and hot reload via a custom binding. | Independent adversarial QA brain, deterministic defect detectors, structured bug repro bundles, and exploratory-to-deterministic test compilation. |
| **Official `dart mcp-server`** | Connects agents to the analyzer, test runner, widget tree, runtime errors, and hot reload via DTD. | Autonomous multi-step UI exploration, Set-of-Mark visual grounding, and adversarial edge-case testing. |
| **`flutter-skill` / `mobile-mcp`** | Exposes UI interaction tools to coding agents over MCP. | Flutter-native source-line attribution, runtime error correlation, dead-control detection, and reproducible bug bundles. |
| **Maestro / Patrol** | Deterministic E2E test runners for CI. | Exploratory bug discovery *before* tests exist, plus compilation of verified flows into deterministic tests. |

**Kestrel's niche:** Separation of concerns between the **builder** (your coding agent) and the **breaker** (Kestrel). Kestrel does not read your implementation code to rationalize why it should work—it reads your goal or spec, tries to break the running app, separates authoritative runtime/deterministic defects from VLM observations, and returns an actionable repro bundle (`repro-prompt.md` + `report.json`).

---

## 2. Core Design Pillars

1.  **Adversarial Separation of Concerns:** Kestrel operates independently from the coding agent, testing against goals and acceptance criteria rather than implementation assumptions.
2.  **Probe-First White-Box Perception:** A lightweight, debug/profile-only in-app probe (`KestrelProbe.install()`) provides exact global element bounds, hit-test occlusion filtering, unicode-safe text/gesture injection, frame-idle settlement, and uncaught error capture across both iOS and Android—without requiring a custom `WidgetsBinding` that conflicts with `integration_test`.
3.  **Deterministic Detectors Over VLM Guessing:** `RenderFlex` overflows, uncaught sync/async exceptions, and dead/unresponsive controls are detected deterministically and treated as authoritative. VLM-reported defects are tagged with evidence requirements to suppress hallucinations.
4.  **Event-Driven Snapshots Over Raw Video:** Capture visual + structural state only after the UI settles. Record video (`simctl recordVideo` / `scrcpy`) strictly as human-review evidence, never as the VLM input stream.
5.  **Exploratory-to-Deterministic Compilation:** Discover bugs with an OpenAI-compatible VLM during development (including local models on LM Studio such as Gemma 4 or Qwen 3.6); compile verified journeys into zero-token deterministic tests for CI.

---

## 3. High-Level System Architecture

```text
+-----------------------------------------------------------------------------+
|                        USER / CODING AGENT INTERFACE                        |
|   CLI (`kestrel verify / snapshot / doctor`)   |   MCP Server (Phase 3)     |
+--------------------------------------+--------------------------------------+
                                       |
                                       v
+-----------------------------------------------------------------------------+
|                         1. ORCHESTRATOR & QA BRAIN                          |
|  +------------------+   +---------------------+   +----------------------+  |
|  | Goal / Spec      |-->| Adversarial Brain   |-->| Budget & Dead-Control|  |
|  | Ingestor         |   | (OpenAI-compat VLM) |   | Guard                |  |
|  +------------------+   +----------+----------+   +----------------------+  |
+------------------------------------+----------------------------------------+
                                     |
          +--------------------------+--------------------------+
          | (Observe)                                           | (Act)
          v                                                     v
+-----------------------------------------+   +-------------------------------+
|       2. HYBRID PERCEPTION ENGINE       |   |  3. INPUT & DEVICE DRIVERS    |
|                                         |   |                               |
|  +-----------------------------------+  |   |  +-------------------------+  |
|  | In-App Idle Detector              |  |   |  | InputDriver (interface) |  |
|  | (SchedulerBinding + timeout)      |  |   |  | -> ProbeInputDriver     |  |
|  +-----------------+-----------------+  |   |  | (tap/type/scroll/back)  |  |
|                    |                    |   |  +------------+------------+  |
|        +-----------+-----------+        |   |               |               |
|        v                       v        |   |  +-------------------------+  |
|  +------------+      +---------------+  |   |  | DeviceDriver (OS tools) |  |
|  | OS Screen  |      | kestrel_probe |  |   |  | simctl (iOS) / adb &    |  |
|  | + SoM Box  |      | + VM Service  |  |   |  | scrcpy (Android)        |  |
|  | Annotator  |      | (Semantics,   |  |   |  | screenshots/video/chaos |  |
|  +-----+------+      |  Hit-Test,    |  |   |  +------------+------------+  |
|        |             |  Error Tap)   |  |   +---------------|---------------+
|        +------+------+-------+          |                   |
|               |                         |                   v
|               v                         |    +-----------------------------+
|     [Unified Observation Bundle]        |    |   RUNNING FLUTTER APP       |
+-----------------------------------------+    |   (iOS Sim / Android Emu)   |
                                               |   - Debug / Profile Mode    |
+-----------------------------------------+    |   - KestrelProbe.install()  |
|      4. ARTIFACT & REPORTER ENGINE      |    |   - VM Service WebSocket    |
|  - report.json + repro-prompt.md        |<---+-----------------------------+
|  - Step screenshots (raw + SoM)         |
|  - HTML Replay & Test Export (Ph 2-3)   |
+-----------------------------------------+
```

---

## 4. Deep Dive into Subsystems

### 4.1 In-App Probe (`packages/kestrel_probe`)

Stock Flutter Widget Inspector extensions (`ext.flutter.inspector.*`) do **not** expose global screen bounding boxes for interactive widgets, nor do they capture uncaught async errors via `PlatformDispatcher.onError`. Therefore, `kestrel_probe` is a lightweight, mandatory debug/profile package installed with one line in `main()`:

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  KestrelProbe.install(); // No-op in kReleaseMode
  runApp(const MyApp());
}
```

Unlike custom-binding approaches, `KestrelProbe.install()` registers VM Service extensions on the existing binding—so it never conflicts with `integration_test` or other bindings.

Registered extensions (`ext.kestrel.*`):
*   `ext.kestrel.version` — Protocol handshake and capability check.
*   `ext.kestrel.snapshot` — Ensures semantics are active, walks `SemanticsNode`s for interactive actions (tap, longPress, setText, scroll) and flags (enabled, checked, textField), computes global logical rects, filters occluded elements via `RendererBinding.instance.hitTestInView`, and attaches widget type, `Key`, and debug `creationLocation` (`file:line:col`). Returns a monotonic `snapshotId` to reject stale-element actions.
*   `ext.kestrel.tap` — Dispatches synthetic `PointerDownEvent` / `PointerUpEvent` through `GestureBinding.instance.handlePointerEvent`.
*   `ext.kestrel.enterText` — Focuses the target `EditableTextState` and calls `userUpdateTextEditingValue` (supporting full Unicode, emojis, and long strings while triggering `onChanged` and `inputFormatters`).
*   `ext.kestrel.scroll` — Dispatches pointer drag sequences along the requested axis.
*   `ext.kestrel.back` — Triggers `Navigator.maybePop` / `SystemNavigator.pop`.
*   `ext.kestrel.waitForIdle` — Resolves when `!SchedulerBinding.hasScheduledFrame && transientCallbackCount == 0` for `quietMs`, with a hard `timeoutMs` fallback for infinite spinners.
*   **Error Tap:** Chains `FlutterError.onError` and `PlatformDispatcher.instance.onError` to emit `kestrel.error` events over `dart:developer.postEvent`, paired with `ext.flutter.inspector.structuredErrors=true`.

### 4.2 Input & Device Abstraction

Input injection and OS-level device operations are separated cleanly:

*   **`InputDriver` interface:** Defaults to `ProbeInputDriver` (identical behavior on iOS Simulator and Android Emulator with zero WDA/idb fragility). Keeping this behind an interface allows plugging in a `MarionetteInputDriver` or OS-level driver later.
*   **`DeviceDriver` interface:** Wraps `xcrun simctl` (iOS) and `adb` / `scrcpy` (Android) strictly for real OS screenshots (so native overlays like the soft keyboard remain visible to the VLM), background video recording, and environment chaos (appearance, font scale, orientation).

*Accepted trade-off:* Synthetic in-app pointer events bypass native OS dialogs (permission prompts, system share sheets) and platform views (`WebView`, `GoogleMap`). OS-level input injection remains an optional future adapter.

### 4.3 Perception, SoM Annotation & Deterministic Detectors

1.  **Set-of-Mark (SoM) Annotator:** Maps each element's logical `bounds` multiplied by `devicePixelRatio` onto the real OS screenshot using pure-Dart `package:image`, draws numbered bounding boxes (`[1]`, `[2]`, …), and downscales to ≤ 720px width for fast, low-token VLM inference.
2.  **Screen Fingerprint & Dead-Control Detector:** Computes a deterministic fingerprint from `route`, interactive element signatures, and visible text. Three consecutive actions yielding zero fingerprint change flag a deterministic `dead_control` defect and stop infinite loops.
3.  **Runtime Monitor:** Subscribes to `Extension` (`Flutter.Error`, `kestrel.error`), `Stderr`, and `Logging` streams on the Dart VM Service, draining alerts per step into authoritative findings with source file/line attribution.

### 4.4 Orchestrator, QA Brain & OpenAI-Compatible VLM

Kestrel runs a bounded **WaitForIdle → Snapshot → Screenshot + SoM → Drain Alerts → Reason → Act → Fingerprint Diff** loop.

*   **OpenAI-Compatible Client:** Works out of the box with local **LM Studio** (`http://localhost:1234/v1` running Gemma 4, Qwen 3.6, etc.), Ollama, vLLM, OpenAI, Gemini's OpenAI-compatible endpoint, and OpenRouter.
*   **Structured Output:** Uses `response_format: json_schema` when supported, falls back to `json_object` / fenced JSON extraction, validates against the `AgentAction` schema, and retries on parse failure.
*   **Adversarial Framing:** Prompts the VLM as a skeptical senior QA engineer (`--mode smoke` vs `--mode adversarial`).

---

## 5. Core Data Contracts (`packages/kestrel_protocol`)

### 5.1 Unified Observation Payload
```json
{
  "step": 4,
  "snapshotId": 4,
  "platform": "ios",
  "route": "/checkout",
  "viewport": { "width": 430, "height": 932, "dpr": 3.0 },
  "runtimeAlerts": [
    {
      "severity": "error",
      "type": "renderflex_overflow",
      "message": "A RenderFlex overflowed by 28 pixels on the right.",
      "source": "lib/screens/checkout_screen.dart:64:12"
    }
  ],
  "elements": [
    {
      "id": 1,
      "kind": "button",
      "widgetType": "ElevatedButton",
      "label": "Apply",
      "enabled": true,
      "bounds": { "left": 300, "top": 410, "width": 96, "height": 48 },
      "source": "lib/screens/checkout_screen.dart:88:14"
    }
  ],
  "visibleText": ["Checkout", "Total: $49.00"]
}
```

### 5.2 Agent Action Schema
```json
{
  "thought": "RenderFlex overflow already logged by runtime monitor. Testing Apply promo button.",
  "findings": [],
  "action": {
    "type": "tap",
    "elementId": 1,
    "expectation": "Validation message appears for empty promo code."
  }
}
```
Supported actions: `tap`, `enterText`, `scroll`, `back`, `wait`, `done` (with `verdict: pass | fail | blocked` and `summary`).

---

## 6. Tech Stack (Dart Pub Workspace)

| Layer | Choice | Rationale |
| :--- | :--- | :--- |
| **Workspace & CLI** | **Dart 3.13+ (`pub workspace`)** | Native `package:vm_service` (15.x), shared immutable protocol models between probe and CLI, zero Node dependency for Flutter teams (`dart pub global activate kestrel`). |
| **In-App Probe** | **Flutter package (`kestrel_probe`)** | Direct access to `SemanticsBinding`, `RendererBinding`, `GestureBinding`, `EditableTextState`, and `FlutterError`. |
| **Image Annotation** | **`package:image`** | Pure Dart, cross-platform PNG decoding, bounding-box drawing, and downscaling with no native binary friction. |
| **VLM Client** | **`package:http` (OpenAI-compat)** | Zero-lock-in adapter covering LM Studio, Ollama, Gemini, OpenAI, and OpenRouter. |
| **MCP Server (Ph 3)** | **`package:dart_mcp`** | Official Dart MCP package for `kestrel mcp`. |

---

## 7. Phased Roadmap

*   **Phase 0–1: Workspace, Spike & CLI MVP (~3–4 weeks)**
    *   Pub workspace (`kestrel_protocol`, `kestrel_probe`, `kestrel`, `examples/buggy_shop`).
    *   De-risking spike verifying VM Service attach, bounds alignment on iOS Sim + Android Emu, gesture/text injection, and LM Studio VLM round-trips.
    *   Full `kestrel doctor`, `kestrel snapshot`, and `kestrel verify` loop with `report.json` and `repro-prompt.md`.
*   **Phase 2: Adversarial Playbook & Evidence (~3–4 weeks)**
    *   Scripted chaos probes (double-tap, boundary inputs, back-stress, keyboard occlusion, 2.0x text scaling, dark mode, rotation).
    *   Background video recording synced to step offsets + single-file HTML replay report.
    *   Optional `HttpOverrides` status capture in `kestrel_probe`.
*   **Phase 3: Ecosystem & Release (~3–4 weeks)**
    *   `kestrel mcp` server (`verify_feature`, `run_adversarial_audit`).
    *   Deterministic test export (`kestrel export --format flutter_test | maestro | patrol`).
    *   GitHub Action, pub.dev release under MIT license.

---

## 8. Engineering Risks & Mitigations

| Risk | Mitigation |
| :--- | :--- |
| **Competitor overlap (Marionette, dart mcp-server)** | Focus strictly on adversarial QA, deterministic detectors, evidence reports, and test export; keep `InputDriver` abstracted so Marionette can be plugged in later. |
| **In-app injection skips native OS layer** | Real OS screenshots remain visible to the VLM (catching keyboard occlusion, etc.); keep OS-level `InputDriver` as an extensible adapter for native dialogs later. |
| **Flutter internal API churn** | Isolate `WidgetInspectorService` / semantics traversal inside `kestrel_probe` and run widget tests against Flutter stable & beta in CI. |
| **VLM hallucinated findings** | Treat deterministic detectors (runtime alerts, dead controls) as authoritative; tag VLM findings with `origin: vlm` and require step/element evidence. |
| **Local VLM JSON formatting variance (LM Studio)** | Progressive structured-output fallback (`json_schema` → `json_object` → fenced JSON extraction) with validation retry. |
| **Dirty app state between runs** | Support `hooks.preRun` commands in `kestrel.yaml` (e.g., simulator reset, `adb shell pm clear`). |
