import 'dart:async';

import 'package:device_root_signals/device_root_signals.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../example/lib/main.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('device_root_signals');
  const detector = DeviceRootSignals();

  void replyWith(String status, List<String> signals) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'check');
      expect(call.arguments, isTrue);
      return {'status': status, 'signals': signals};
    });
  }

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('returns typed and immutable evidence without duplicate IDs', () async {
    replyWith('complete', [
      'android.su_executable',
      'android.su_executable',
      'android.test_keys',
    ]);

    final report = await detector.check();
    expect(report.platform, RootSignalPlatform.android);
    expect(report.status, RootSignalStatus.evidenceFound);
    expect(report.evidence, [RootSignalKind.androidSuExecutable]);
    expect(report.observations, [RootSignalKind.androidTestKeys]);
    expect(report.failure, isNull);
    expect(report.evidence.clear, throwsUnsupportedError);
    expect(report.observations.clear, throwsUnsupportedError);
  });

  test('engineering indicators do not combine into evidence', () async {
    replyWith('complete', [
      'android.engineering_build',
      'android.test_keys',
      'android.non_production_su',
    ]);

    final report = await detector.check();
    expect(report.status, RootSignalStatus.noEvidence);
    expect(report.evidence, isEmpty);
    expect(report.observations, [
      RootSignalKind.androidEngineeringBuild,
      RootSignalKind.androidTestKeys,
      RootSignalKind.androidNonProductionSu,
    ]);
  });

  test(
    'maps the three extended Android identifiers to strong evidence',
    () async {
      replyWith('complete', [
        'android.magisk_mount',
        'android.root_tool_executable',
        'android.privileged_su',
      ]);
      final report = await detector.check();
      expect(report.status, RootSignalStatus.evidenceFound);
      expect(report.evidence, [
        RootSignalKind.androidMagiskMount,
        RootSignalKind.androidRootToolExecutable,
        RootSignalKind.androidPrivilegedSu,
      ]);
      expect(
        report.evidence.map((kind) => kind.strength),
        everyElement(RootSignalStrength.strong),
      );
    },
  );

  test('maps old and paired iOS identifiers in a partial report', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    replyWith('probe_failed', [
      'ios.bootstrap_visible',
      'ios.rootless_bootstrap_pair',
      'ios.rootless_bootstrap_pair',
      'ios.legacy_bootstrap_pair',
    ]);
    final report = await detector.check();
    expect(report.status, RootSignalStatus.failed);
    expect(report.failure, RootSignalFailure.probeFailed);
    expect(report.evidence, [
      RootSignalKind.iosBootstrapVisible,
      RootSignalKind.iosRootlessBootstrapPair,
      RootSignalKind.iosLegacyBootstrapPair,
    ]);
    expect(report.evidence.first.strength, RootSignalStrength.moderate);
    expect(
      report.evidence.skip(1).map((kind) => kind.strength),
      everyElement(RootSignalStrength.strong),
    );
  });

  test(
    'empty checks and partial probe failures have distinct status',
    () async {
      replyWith('complete', []);
      final empty = await detector.check();
      expect(empty.status, RootSignalStatus.noEvidence);
      expect(empty.observations, isEmpty);
      expect(empty.failure, isNull);

      replyWith('probe_failed', []);
      final failed = await detector.check();
      expect(failed.status, RootSignalStatus.failed);
      expect(failed.evidence, isEmpty);
      expect(failed.failure, RootSignalFailure.probeFailed);

      replyWith('probe_failed', ['android.effective_root']);
      final partial = await detector.check();
      expect(partial.status, RootSignalStatus.failed);
      expect(partial.evidence, [RootSignalKind.androidEffectiveRoot]);
      expect(partial.failure, RootSignalFailure.probeFailed);
    },
  );

  test('simulator is unsupported and a missing iOS plugin is failed', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    replyWith('unsupported', []);
    final simulator = await detector.check();
    expect(simulator.platform, RootSignalPlatform.ios);
    expect(simulator.status, RootSignalStatus.unsupported);
    expect(simulator.failure, isNull);

    messenger.setMockMethodCallHandler(channel, null);
    final missing = await detector.check();
    expect(missing.status, RootSignalStatus.failed);
    expect(missing.failure, RootSignalFailure.pluginUnavailable);

    replyWith('complete', [
      'ios.bootstrap_visible',
      'ios.restricted_directory_accessible',
    ]);
    final ios = await detector.check();
    expect(ios.status, RootSignalStatus.evidenceFound);
    expect(ios.evidence, [
      RootSignalKind.iosBootstrapVisible,
      RootSignalKind.iosRestrictedDirectoryAccessible,
    ]);
  });

  test('desktop returns unsupported without contacting native code', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => fail('A desktop check must not invoke the channel.'),
    );

    final report = await detector.check();
    expect(report.platform, RootSignalPlatform.other);
    expect(report.status, RootSignalStatus.unsupported);
    expect(report.evidence, isEmpty);
  });

  test(
    'unknown, malformed, and cross-platform replies fail explicitly',
    () async {
      for (final reply in [
        {'status': 'unknown', 'signals': []},
        {
          'status': 'complete',
          'signals': ['future.signal'],
        },
        {
          'status': 'complete',
          'signals': ['ios.effective_root'],
        },
        {
          'status': 'complete',
          'signals': [42],
        },
        {'status': 'complete', 'signals': null},
        {
          'status': 'unsupported',
          'signals': ['android.effective_root'],
        },
        null,
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => reply);
        final report = await detector.check();
        expect(report.status, RootSignalStatus.failed);
        expect(report.failure, RootSignalFailure.invalidResponse);
      }
    },
  );

  test('platform errors expose only the typed failure', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'error', message: '/data'),
    );

    final report = await detector.check();
    expect(report.status, RootSignalStatus.failed);
    expect(report.failure, RootSignalFailure.platformError);
  });

  test(
    'late replies leave a timed-out report and later check intact',
    () async {
      final late = Completer<Object?>();
      messenger.setMockMethodCallHandler(channel, (_) => late.future);
      final pending = detector.check(
        deadline: const Duration(milliseconds: 25),
      );
      final timedOut = await pending;
      expect(timedOut.status, RootSignalStatus.failed);
      expect(timedOut.failure, RootSignalFailure.deadlineExceeded);

      replyWith('complete', []);
      final next = await detector.check();
      late.complete({
        'status': 'complete',
        'signals': ['android.effective_root'],
      });
      await Future<void>.delayed(Duration.zero);
      expect(next.status, RootSignalStatus.noEvidence);
      expect(timedOut.evidence, isEmpty);
      expect(timedOut.failure, RootSignalFailure.deadlineExceeded);
    },
  );

  test('rejects deadlines outside the documented bounds', () async {
    await expectLater(
      detector.check(deadline: Duration.zero),
      throwsArgumentError,
    );
    await expectLater(
      detector.check(deadline: const Duration(milliseconds: 5001)),
      throwsArgumentError,
    );

    replyWith('complete', []);
    final report = await detector.check(deadline: const Duration(seconds: 5));
    expect(report.status, RootSignalStatus.noEvidence);
  });

  testWidgets('example checks only on demand and displays the report', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = null;
    var invocations = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      invocations++;
      return {
        'status': 'complete',
        'signals': ['android.su_executable', 'android.test_keys'],
      };
    });

    await tester.pumpWidget(const MaterialApp(home: SignalScreen()));
    expect(invocations, 0);
    await tester.tap(find.text('Check local signals'));
    await tester.pumpAndSettle();

    expect(invocations, 1);
    expect(find.text('Evidence found'), findsOneWidget);
    expect(find.text('android.su_executable (moderate)'), findsOneWidget);
    expect(find.text('Weak observations'), findsOneWidget);
    expect(find.text('android.test_keys'), findsOneWidget);
  });
}
