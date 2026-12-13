# Kestrel: White-Box Vision QA Agent for Flutter Applications

> **Tagline:** *An adversarial AI QA engineer that uses your Flutter app like a human—with X-ray vision into the Dart runtime.*

---

## 1. Project Identity & Naming

### Recommended Name: **Kestrel**
*   **Why it fits:** A kestrel is a small falcon famous for **windhovering**—holding steady in mid-air while scanning the ground below with extraordinary visual acuity, including the ability to see ultraviolet trails invisible to the naked eye.
*   **The metaphor:**
    *   Subtle nod to Flutter's avian heritage without infringing on Flutter or Dash trademarks.
    *   **Sharp vision + ultraviolet trails** maps directly to the tool's core superpower: looking at the rendered UI pixels like a human user while simultaneously seeing invisible runtime signals (Dart VM exceptions, widget trees, `RenderFlex` overflows, and network failures).
    *   Clean, memorable developer ergonomics: `kestrel verify`, `kestrel explore`, `kestrel mcp`.

*Runner-up alternatives if you prefer a different tone:*
*   **Sightline** — Emphasizes visual verification and clear feedback loops.
*   **Flint** — Short, sharp; evokes striking the app to see where sparks (bugs) fly.
*   **Verve** — Lighter, Flutter-adjacent, emphasizes live interactive motion.

---

## 2. Executive Summary & Problem Statement

AI coding agents (Claude Code, Cursor, Codex, Windsurf) have dramatically accelerated Flutter UI and feature generation. However, they have shifted the bottleneck from **writing code** to **verifying product quality**:

1.  **The Confirmation Bias Trap:** When the same coding agent writes a feature and its widget/unit tests, passing tests often validate the agent's internal assumptions rather than real user behavior. Mocked dependencies hide real integration failures, clipped layouts, dead buttons, and broken navigation stacks.
2.  **The Black-Box Mobile Agent Gap:** Existing open-source mobile agents (e.g., `mobile-mcp`, Midscene.js, Droidrun) treat mobile apps as opaque black boxes. Because Flutter renders its own UI onto a canvas via Impeller/Skia rather than using native UIKit/Android Views, native OS accessibility trees are frequently sparse or incomplete unless developers manually wire up `Semantics` widgets everywhere.
3.  **The Video-Streaming Cost & Latency Trap:** Piping raw 30–60 fps `scrcpy` video streams directly into Vision-Language Models (VLMs) burns massive token budgets on static frames, introduces platform asymmetry (`scrcpy` is Android-only), and still misses silent runtime errors that don't visibly crash the screen.

**Kestrel's Solution:** A **Flutter-first, white-box agentic QA runner** that operates independently from the coding agent. Kestrel interacts with real iOS Simulators and Android Emulators through an event-driven perception loop—fusing **Set-of-Mark annotated screenshots** with a live **Flutter VM Service** connection—and outputs actionable bug bundles (plus deterministic regression tests) that can be fed straight back into any coding agent.

---

## 3. Core Design Pillars

1.  **The "White-Box User" Model:** Interact strictly like a human on the glass (taps, swipes, text input, system back gestures), while observing the app with X-ray vision via the Dart VM Service protocol to catch layout overflows, uncaught async errors, and frame drops the instant they occur.
2.  **Adversarial Separation of Concerns:** Kestrel does not read your implementation code to decide what *should* work. It reads your feature spec, acceptance criteria, or `git diff` summary and actively tries to break the user experience across edge cases.
3.  **Event-Driven Snapshots Over Raw Video:** Capture visual + structural state *only after the UI settles* following an action. Run background video capture (`scrcpy` / `simctl`) solely as an evidence recorder for human review, never as the VLM's primary input stream.
4.  **Exploratory-to-Deterministic Compilation:** Use expensive VLM reasoning during development to discover bugs and verify flows; then compile verified journeys into fast, zero-token deterministic tests (Flutter `integration_test` or Maestro YAML) for CI/CD.

---

## 4. High-Level System Architecture

```text
+-----------------------------------------------------------------------------+
|                        USER / CODING AGENT INTERFACE                        |
|        CLI (`kestrel verify --goal ...`)    |    MCP Server (`kestrel mcp`) |
+--------------------------------------+--------------------------------------+
                                       |
                                       v
+-----------------------------------------------------------------------------+
|                         1. ORCHESTRATOR & QA BRAIN                          |
|  +------------------+   +---------------------+   +----------------------+  |
|  | Context Ingestor |   | Adversarial Planner |   | Loop & Budget Guard  |  |
|  | (Spec / Git Diff)|-->| (VLM + Chaos Rules) |-->| (Max steps / Cycles) |  |
|  +------------------+   +----------+----------+   +----------------------+  |
+------------------------------------+----------------------------------------+
                                     |
          +--------------------------+--------------------------+
          | (Observe)                                           | (Act)
          v                                                     v
+-----------------------------------------+   +-------------------------------+
|       2. HYBRID PERCEPTION ENGINE       |   |  3. DEVICE ACTION ABSTRACTION |
|                                         |   |                               |
|  +-----------------------------------+  |   |  +-------------------------+  |
|  | UI-Settlement Detector            |  |   |  | Unified Driver API      |  |
|  | (Frame idle + pHash diffing)      |  |   |  | tap / swipe / type /    |  |
|  +-----------------+-----------------+  |   |  | rotate / network / font |  |
|                    |                    |   |  +------------+------------+  |
|        +-----------+-----------+        |   |               |               |
|        v                       v        |   |       +-------+-------+       |
|  +------------+      +---------------+  |   |       v               v       |
|  | Screenshot |      | Flutter VM    |  |   |  +---------+     +---------+  |
|  | + SoM Box  |      | Service Tap   |  |   |  | Android |     |   iOS   |  |
|  | Annotator  |      | (Widget Tree, |  |   |  | (ADB /  |     | (simctl |  |
|  +-----+------+      |  RenderBoxes, |  |   |  |  scrcpy)|     |  / WDA) |  |
|        |             |  Logs/Errors) |  |   |  +----+----+     +----+----+  |
|        +------+------+-------+          |   +-------|---------------|-------+
|               |                         |           |               |
|               v                         |           +-------+-------+
|     [Unified Observation Bundle]        |                   |
+-----------------------------------------+                   v
                                          |    +-----------------------------+
+-----------------------------------------+    |   RUNNING FLUTTER APP       |
|      4. ARTIFACT & COMPILER ENGINE      |    |   (iOS Sim / Android Emu)   |
|  - Bug Repro Bundle (MD/JSON for Agent) |    |   - Debug / Profile Mode    |
|  - Synced Video Replay + HTML Timeline  |<---|   - VM Service WebSocket    |
|  - Deterministic Test Compiler          |    |   - Background Recorder     |
+-----------------------------------------+    +-----------------------------+
```

---

## 5. Deep Dive into Subsystems

### 5.1 Hybrid Perception Engine (The Unfair Advantage)

Instead of guessing `(x, y)` coordinates on raw screenshots or relying on brittle Android/iOS accessibility dumps, Kestrel merges two live data streams:

1.  **Flutter VM Service Bridge (JSON-RPC over WebSocket):**
    When launching or attaching to a running Flutter app (`flutter run --machine` exposes the `ws://127.0.0.1:<port>/ws` URI), Kestrel subscribes to:
    *   **Layout & Interactive Geometry:** Calls Flutter's widget inspector extensions (`ext.flutter.inspector.getRootWidgetSummaryTree` and RenderObject bounds) to extract every visible interactive widget (`ElevatedButton`, `InkWell`, `GestureDetector`, `TextField`, `ListView`, etc.) along with its exact logical screen bounding box, widget type, `Key` (if present), and source file/line metadata (`creationLocation`).
    *   **Live Error & Diagnostic Streams:** Subscribes to `Flutter.Error`, `Stderr`, `Stdout`, and `Extension` streams. This instantly flags:
        *   `RenderFlex overflowed by X pixels` (yellow-and-black tape errors)
        *   Uncaught Dart `Future` / `Zone` exceptions
        *   Broken image asset loads and `setState() called after dispose()` warnings
    *   **Optional Lightweight Dev-Only Companion Package (`kestrel_probe`):** An optional 100-line Dart dev-dependency that registers custom VM Service extensions for inspecting active `Navigator`/`GoRouter` route names and capturing HTTP status codes (4xx/5xx) without modifying app business logic.

2.  **Set-of-Mark (SoM) Visual Annotator:**
    *   Captures a clean PNG screenshot of the simulator/emulator.
    *   Maps the Flutter RenderObject bounding boxes (scaled by `devicePixelRatio`) onto the screenshot, filtering out occluded or zero-size elements.
    *   Draws high-contrast numbered bounding boxes (`[1]`, `[2]`, `[3]`...) directly onto an annotated copy of the image sent to the VLM.
    *   **Why this matters:** Even smaller, cheaper, or local VLMs struggle to output pixel-accurate `(x, y)` coordinates, but they excel at semantic selection (`tap(element_id: 7)`).

3.  **UI-Settlement Detector (Replacing Continuous Video Polling):**
    After executing an action, Kestrel waits for the UI to settle before taking the next VLM turn:
    *   Waits a minimal debounce window (e.g., `250ms`), then polls frame rasterization activity via VM Service (`Flutter.Frame` events) or compares lightweight perceptual hashes (`pHash`) of consecutive frames until two frames stabilize—up to a configurable max wait (e.g., `4s` for network loaders).
    *   This eliminates wasted VLM calls during page transitions and animations while ensuring tests don't flake on slow network responses.

### 5.2 Device Action Abstraction & Background Recording

To avoid maintaining fragile low-level OS touch drivers from scratch in v0.1, Kestrel defines a clean internal `DeviceDriver` TypeScript interface and wraps proven platform primitives:

| Capability | Android Implementation | iOS Simulator Implementation |
| :--- | :--- | :--- |
| **Input (Tap, Swipe, Text)** | `adb shell input` (or `mobile-mcp` / `uiautomator2` bridge for complex gestures) | `xcrun simctl` + WebDriverAgent (WDA) or `idb` / `sim-use` daemon |
| **Screenshots** | `adb exec-out screencap -p` | `xcrun simctl io booted screenshot` |
| **Background Video Replay** | `scrcpy --no-playback --no-audio --record session.mp4` | `xcrun simctl io booted recordVideo session.mp4` |
| **Environment Chaos** | `adb shell svc wifi disable`, `adb shell settings put system font_scale 2.0`, `adb shell input keyevent 4` (Back) | `xcrun simctl ui booted appearance dark`, `xcrun simctl status_bar`, WDA orientation/font triggers |

**Timestamp Synchronization:** Every action executed by Kestrel logs `session_offset_ms` relative to the video recorder's start timestamp. When a bug occurs at `t = 14,200ms`, the HTML report automatically links directly to `12s–16s` of the MP4 clip.

### 5.3 Orchestrator & Adversarial QA Brain

Kestrel runs a bounded **Observe $\rightarrow$ Reason $\rightarrow$ Act $\rightarrow$ Assert** loop driven by a VLM (configurable: Gemini, Claude, OpenAI, or local Ollama/vLLM endpoints).

*   **Role Separation:** The system prompt explicitly frames the agent as a **skeptical senior QA engineer** whose success metric is *finding real user-facing defects*, not confirming that the happy path passes.
*   **Built-In "Chaos Playbook" Modes:**
    *   `--mode smoke`: Verify the stated user journey cleanly end-to-end.
    *   `--mode adversarial`: Actively injects edge-case probes on interactive screens:
        *   **Double-Tap Stress:** Rapidly taps primary submission/payment buttons twice to test idempotency and duplicate requests.
        *   **Keyboard Occlusion Check:** Focuses bottom-aligned `TextField`s and verifies via RenderBox geometry + vision that the submit CTA remains reachable when the soft keyboard appears.
        *   **Boundary Inputs:** Tests empty submissions, whitespace-only strings, emojis, and 200-character strings.
        *   **Navigation Integrity:** Triggers system Back gestures / hardware back button mid-flow to catch dead ends or broken state resets.
        *   **Accessibility & Layout Stress:** Toggles dark mode, rotation, or `2.0x` font scaling to trigger hidden `RenderFlex` overflows.
*   **Loop & Cost Guards:** Tracks visited screen fingerprints (route name + structural widget hash). If the agent takes 3 consecutive actions that yield zero UI state change, Kestrel flags a **"Dead/Unresponsive Control"** defect rather than burning tokens in an infinite loop.

### 5.4 Artifact & Deterministic Compiler Engine

Every Kestrel run outputs a self-contained directory (`.kestrel/runs/<timestamp>/`):

1.  **Coding-Agent Repro Bundle (`repro-prompt.md` + `report.json`):**
    Designed specifically to be pasted back into Cursor/Claude Code—or returned directly as an MCP tool response—containing:
    *   Exact reproduction steps taken.
    *   Before/after screenshots (with the offending widget highlighted).
    *   Captured Dart stack trace + exact widget source file/line (`lib/features/checkout/checkout_screen.dart:142`) pulled from the Flutter VM Service.
2.  **Interactive HTML Replay Report (`index.html`):**
    A zero-dependency static HTML dashboard showing the timeline of steps, SoM screenshots, synced `scrcpy`/`simctl` video playback, runtime logs, and severity-tagged findings.
3.  **Deterministic Test Compiler (`kestrel export`):**
    Translates a successful exploratory trace into repeatable test code:
    *   **Target A (Flutter Native):** Generates a `integration_test/<flow>_test.dart` file using widget `Key`s (when available), semantic labels, or widget types discovered via the VM Service.
    *   **Target B (Maestro):** Generates a `.maestro/<flow>.yaml` flow for cross-platform CI execution.

---

## 6. Core Data Contracts

### 6.1 Unified Observation Payload (Sent to VLM)
Keeping the text context compact is critical for fast, low-cost loops. Kestrel prunes the Flutter widget tree down to interactive elements and visible text:

```json
{
  "step": 4,
  "platform": "android",
  "route": "/checkout",
  "viewport": { "width": 412, "height": 915, "dpr": 2.625 },
  "runtime_alerts_since_last_step": [
    {
      "severity": "ERROR",
      "type": "RENDERFLEX_OVERFLOW",
      "message": "A RenderFlex overflowed by 28 pixels on the right.",
      "source": "lib/widgets/promo_banner.dart:64:12"
    }
  ],
  "interactive_elements": [
    { "id": 1, "widget": "IconButton", "label": "Back", "bounds": [8, 44, 56, 92] },
    { "id": 2, "widget": "TextField", "hint": "Promo code", "value": "", "bounds": [16, 410, 290, 466] },
    { "id": 3, "widget": "ElevatedButton", "label": "Apply", "enabled": true, "bounds": [300, 410, 396, 466] },
    { "id": 4, "widget": "ElevatedButton", "label": "Pay $49.00", "enabled": true, "bounds": [16, 820, 396, 876] }
  ]
}
```
*(Paired with the Set-of-Mark annotated screenshot image.)*

### 6.2 Agent Action Schema (Returned by VLM)

```json
{
  "thought": "There is a RenderFlex overflow on the promo banner. I will log this visual bug, then test submitting an empty promo code to see if validation handles it cleanly.",
  "findings": [
    {
      "severity": "medium",
      "category": "layout_overflow",
      "title": "Promo banner overflows horizontally by 28px on checkout screen",
      "evidence_source": "lib/widgets/promo_banner.dart:64:12"
    }
  ],
  "action": {
    "type": "tap",
    "element_id": 3,
    "expectation": "Validation error message appears; app does not crash or apply a blank discount."
  }
}
```

---

## 7. Recommended Tech Stack

| Layer | Choice | Rationale |
| :--- | :--- | :--- |
| **Core Runtime & CLI** | **TypeScript (Node.js 22+ / Bun)** | First-class SDK support for all major VLM providers, official `@modelcontextprotocol/sdk` for MCP server mode, fast CLI packaging (`npx kestrel`), and broad open-source contributor pool. |
| **Flutter VM Service Client** | Custom lightweight JSON-RPC 2.0 WebSocket client (`ws`) | The Dart VM Service Protocol is clean JSON-RPC over WebSockets—no heavy Dart runtime required inside Kestrel itself. |
| **Image Annotation & Diffing** | `sharp` (or `@napi-rs/canvas`) | Fast native bounding-box overlays for Set-of-Mark annotations and rapid frame comparison. |
| **VLM Provider Layer** | Vercel AI SDK (`ai`) or OpenAI-compatible adapter | Pluggable model routing: use a strong multimodal model for planning/visual assertions, or a local VLM (Ollama/Qwen-VL) for zero-cost loops. |
| **Optional Flutter Companion** | `kestrel_probe` (Dart dev package) | Purely optional; unlocks route-name tracking and Dio/http error interception for teams that want deeper white-box telemetry. |

*Alternative Consideration:* Building the CLI in **Dart** offers native `package:vm_service` types and feels right at home to Flutter purists (`dart pub global activate kestrel`), at the trade-off of slightly slower AI/MCP ecosystem integration. Starting in TypeScript maximizes open-source reach across both Flutter and AI-agent developer communities.

---

## 8. Phased Roadmap: Personal Workflow $\rightarrow$ Open Source

### Phase 1: Personal Workflow MVP (Weeks 1–3)
*Goal: Validate the loop on your own Flutter apps as fast as possible.*
*   **Scope:** Android Emulator only (ADB + `scrcpy` recording) to avoid iOS WDA setup friction initially.
*   Spawn or attach to `flutter run --machine`, parse the VM Service URI, and listen for `Flutter.Error` + `RenderFlex` overflows.
*   Build the basic Observe $\rightarrow$ SoM Annotate $\rightarrow$ VLM Decide $\rightarrow$ `adb input` loop with a 20-step safety cap.
*   Output a simple terminal summary + `repro-prompt.md` + screenshots folder you can feed back to your coding agent.

### Phase 2: Flutter White-Box Superpowers & iOS Support (Weeks 4–7)
*Goal: Deliver capabilities no generic mobile agent has.*
*   Integrate Flutter Widget Inspector VM extensions to map exact `RenderBox` bounds and `creationLocation` (file + line number) onto every interactive element and bug finding.
*   Add iOS Simulator driver (`xcrun simctl` + WebDriverAgent / lightweight driver bridge) and `simctl recordVideo`.
*   Implement the UI-Settlement Detector (`Flutter.Frame` idle + `pHash`) to cut latency and VLM token cost.
*   Add Adversarial Playbook v1 (double-tap, empty inputs, `2.0x` font scale, back-button stress).

### Phase 3: Open-Source v1.0 & Agent Ecosystem Integration (Weeks 8–12)
*Goal: Package for community adoption and CI workflows.*
*   Ship **Kestrel MCP Server** (`kestrel mcp`) so coding agents can invoke Kestrel as a dedicated QA verifier tool (`verify_feature`, `run_adversarial_audit`) and receive structured failure traces automatically.
*   Build the single-file **Interactive HTML Replay Report** syncing video, step logs, and VM Service exceptions.
*   Build **Deterministic Export v1** (`kestrel export --format maestro` and `--format flutter_test`).
*   Open-source launch under **MIT or Apache-2.0** license with a sample buggy Flutter demo app so anyone can run `npx kestrel verify` in under 2 minutes.

---

## 9. Engineering Risks & Mitigations

| Risk | Why It Happens | Mitigation Strategy |
| :--- | :--- | :--- |
| **VM Service Unavailable in Release Builds** | Flutter strips the VM Service and widget inspector metadata in `--release` mode. | Position Kestrel primarily for `--debug` and `--profile` development/staging builds; gracefully fall back to pure Vision + OS Accessibility mode if no VM Service URI is detected. |
| **VLM Token Cost & Slow Loops** | Sending full-resolution screenshots every step adds up quickly. | Downscale screenshots to ~720p max width before VLM upload; only fire after UI settlement; prune the widget tree to interactive nodes; support cheap/local VLMs for navigation and frontier VLMs only for final visual assertions. |
| **Dirty App State Between Runs** | Leftover auth tokens, cached SQLite DBs, or half-completed forms make tests inconsistent. | Support pre-run lifecycle hooks in `kestrel.config.yaml` (e.g., `adb shell pm clear <pkg>`, `simctl uninstall/install`, or hitting a local test-seed endpoint). |
| **iOS Driver Setup Friction** | WebDriverAgent on macOS can break across Xcode updates. | Keep the `DeviceDriver` interface strictly decoupled so Kestrel can delegate iOS touch injection to maintained community adapters (like `sim-use` or `idb`) rather than maintaining WDA internals directly. |
| **Authentication / OTP Gates** | Exploratory agents get stuck on login screens or 2FA prompts. | Support a `setup_flow` config block (deterministic login credentials or deep-link auth bypass for dev builds) that runs before the exploratory QA agent takes over. |

---

## 10. Immediate Next Steps (Weekend Prototype Checklist)

To prove the core magic before writing any framework boilerplate:

1.  Run one of your existing Flutter apps with `flutter run --machine` and write a 50-line script that connects to its WebSocket VM Service URI and prints live `Flutter.Error` events + the active widget tree JSON.
2.  Overlay the returned widget bounding boxes onto an `adb screencap` PNG to verify coordinate alignment across device pixel ratios.
3.  Send that single annotated image + JSON to a multimodal LLM with a 1-paragraph adversarial QA prompt and execute its returned `tap(id)` via `adb shell input tap`.
4.  Once that 3-step vertical slice works reliably on one screen, wrap it into the `kestrel` CLI loop.