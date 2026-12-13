import 'package:kestrel_protocol/kestrel_protocol.dart';

import '../session/app_session.dart';

/// Abstraction for inspecting UI structure and executing user actions.
///
/// Defaults to [ProbeInputDriver]; keeping this behind an interface allows
/// plugging in a Marionette or OS-level driver later without changing the loop.
abstract interface class InputDriver {
  /// Waits until the UI settles or [timeoutMs] elapses.
  Future<bool> waitForIdle({int quietMs = 250, int timeoutMs = 4000});

  /// Captures the current [UiSnapshot].
  Future<UiSnapshot> snapshot();

  /// Executes [action] against [snapshotId].
  Future<void> execute(AgentAction action, {required int snapshotId});
}

/// [InputDriver] backed by `kestrel_probe` VM service extensions.
final class ProbeInputDriver implements InputDriver {
  /// Creates a [ProbeInputDriver].
  const ProbeInputDriver(this.session);

  /// Connected [AppSession].
  final AppSession session;

  @override
  Future<bool> waitForIdle({int quietMs = 250, int timeoutMs = 4000}) async {
    final raw = await session.callExtension(
      KestrelExtensions.waitForIdle,
      args: <String, String>{'quietMs': '$quietMs', 'timeoutMs': '$timeoutMs'},
    );
    return raw['settled'] as bool? ?? false;
  }

  @override
  Future<UiSnapshot> snapshot() async {
    final raw = await session.callExtension(KestrelExtensions.snapshot);
    return UiSnapshot.fromJson(raw);
  }

  @override
  Future<void> execute(AgentAction action, {required int snapshotId}) async {
    switch (action) {
      case TapAction(:final elementId):
        await session.callExtension(
          KestrelExtensions.tap,
          args: <String, String>{
            'elementId': '$elementId',
            'snapshotId': '$snapshotId',
          },
        );
      case EnterTextAction(:final elementId, :final text):
        await session.callExtension(
          KestrelExtensions.enterText,
          args: <String, String>{
            'elementId': '$elementId',
            'snapshotId': '$snapshotId',
            'text': text,
          },
        );
      case ScrollAction(:final direction, :final elementId, :final distance):
        await session.callExtension(
          KestrelExtensions.scroll,
          args: <String, String>{
            'direction': direction.name,
            if (elementId != null) 'elementId': '$elementId',
            'snapshotId': '$snapshotId',
            'distance': '$distance',
          },
        );
      case BackAction():
        await session.callExtension(KestrelExtensions.back);
      case WaitAction(:final durationMs):
        await Future<void>.delayed(Duration(milliseconds: durationMs));
      case DoneAction():
        return;
    }
  }
}
