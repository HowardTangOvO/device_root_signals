/// One-shot local signals of Android root and iOS jailbreak.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The kind of host whose signals were requested.
enum RootSignalPlatform { android, ios, other }

/// The outcome of one request.
enum RootSignalStatus {
  /// The checks completed and returned at least one evidence signal.
  evidenceFound,

  /// The checks completed without evidence. Weak observations may be present.
  noEvidence,

  /// The host does not support these checks.
  unsupported,

  /// The request did not complete. A native probe failure may include partial results.
  failed,
}

/// Why a request failed.
enum RootSignalFailure {
  deadlineExceeded,
  pluginUnavailable,
  platformError,
  probeFailed,
  invalidResponse,
}

/// How directly a signal relates to elevated privileges or a jailbreak.
enum RootSignalStrength { observation, moderate, strong }

/// Signal definitions. Use [id] for a stable identifier.
enum RootSignalKind {
  androidEffectiveRoot(
    'android.effective_root',
    RootSignalPlatform.android,
    RootSignalStrength.strong,
  ),
  androidSuExecutable(
    'android.su_executable',
    RootSignalPlatform.android,
    RootSignalStrength.moderate,
  ),
  androidSystemWritable(
    'android.system_writable',
    RootSignalPlatform.android,
    RootSignalStrength.moderate,
  ),
  androidEngineeringBuild(
    'android.engineering_build',
    RootSignalPlatform.android,
    RootSignalStrength.observation,
  ),
  androidTestKeys(
    'android.test_keys',
    RootSignalPlatform.android,
    RootSignalStrength.observation,
  ),
  androidNonProductionSu(
    'android.non_production_su',
    RootSignalPlatform.android,
    RootSignalStrength.observation,
  ),
  iosEffectiveRoot(
    'ios.effective_root',
    RootSignalPlatform.ios,
    RootSignalStrength.strong,
  ),
  iosBootstrapVisible(
    'ios.bootstrap_visible',
    RootSignalPlatform.ios,
    RootSignalStrength.moderate,
  ),
  iosRestrictedDirectoryAccessible(
    'ios.restricted_directory_accessible',
    RootSignalPlatform.ios,
    RootSignalStrength.moderate,
  ),
  androidMagiskMount(
    'android.magisk_mount',
    RootSignalPlatform.android,
    RootSignalStrength.strong,
  ),
  androidRootToolExecutable(
    'android.root_tool_executable',
    RootSignalPlatform.android,
    RootSignalStrength.strong,
  ),
  androidPrivilegedSu(
    'android.privileged_su',
    RootSignalPlatform.android,
    RootSignalStrength.strong,
  ),
  iosRootlessBootstrapPair(
    'ios.rootless_bootstrap_pair',
    RootSignalPlatform.ios,
    RootSignalStrength.strong,
  ),
  iosLegacyBootstrapPair(
    'ios.legacy_bootstrap_pair',
    RootSignalPlatform.ios,
    RootSignalStrength.strong,
  );

  const RootSignalKind(this.id, this.platform, this.strength);

  final String id;
  final RootSignalPlatform platform;
  final RootSignalStrength strength;
}

/// Immutable outcome of a local check.
final class RootSignalReport {
  RootSignalReport._(
    this.platform,
    this.status, {
    Iterable<RootSignalKind> signals = const [],
    this.failure,
  }) : evidence = List.unmodifiable(
         signals.where((s) => s.strength != RootSignalStrength.observation),
       ),
       observations = List.unmodifiable(
         signals.where((s) => s.strength == RootSignalStrength.observation),
       );

  final RootSignalPlatform platform;
  final RootSignalStatus status;
  final List<RootSignalKind> evidence;
  final List<RootSignalKind> observations;
  final RootSignalFailure? failure;
}

/// Runs local checks on demand, once per call.
final class DeviceRootSignals {
  const DeviceRootSignals();

  static const _channel = MethodChannel('device_root_signals');
  static final _kindsById = {
    for (final kind in RootSignalKind.values) kind.id: kind,
  };

  /// Waits up to [deadline] for the native reply.
  ///
  /// The deadline must be positive and at most five seconds. After it expires,
  /// an in-progress native check may finish, but its reply is ignored.
  Future<RootSignalReport> check({
    Duration deadline = const Duration(seconds: 1),
  }) async {
    if (deadline <= Duration.zero || deadline > const Duration(seconds: 5)) {
      throw ArgumentError.value(
        deadline,
        'deadline',
        'Must be positive and at most five seconds.',
      );
    }

    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android when !kIsWeb => RootSignalPlatform.android,
      TargetPlatform.iOS when !kIsWeb => RootSignalPlatform.ios,
      _ => RootSignalPlatform.other,
    };
    if (platform == RootSignalPlatform.other) {
      return RootSignalReport._(platform, RootSignalStatus.unsupported);
    }

    RootSignalReport failed(RootSignalFailure failure) =>
        RootSignalReport._(platform, RootSignalStatus.failed, failure: failure);

    try {
      final reply = await _channel
          .invokeMethod<Object?>('check', true)
          .timeout(deadline);
      return _decode(platform, reply);
    } on TimeoutException {
      return failed(RootSignalFailure.deadlineExceeded);
    } on MissingPluginException {
      return failed(RootSignalFailure.pluginUnavailable);
    } on PlatformException {
      return failed(RootSignalFailure.platformError);
    } on FormatException {
      return failed(RootSignalFailure.invalidResponse);
    }
  }

  static RootSignalReport _decode(RootSignalPlatform platform, Object? reply) {
    if (reply case {'status': final String status, 'signals': final List ids}) {
      final signals = <RootSignalKind>{};
      for (final id in ids) {
        final kind = _kindsById[id];
        if (kind == null || kind.platform != platform) {
          throw const FormatException('Unknown or misplaced root signal.');
        }
        signals.add(kind);
      }

      switch (status) {
        case 'complete':
          final hasEvidence = signals.any(
            (s) => s.strength != RootSignalStrength.observation,
          );
          return RootSignalReport._(
            platform,
            hasEvidence
                ? RootSignalStatus.evidenceFound
                : RootSignalStatus.noEvidence,
            signals: signals,
          );
        case 'unsupported' when signals.isEmpty:
          return RootSignalReport._(platform, RootSignalStatus.unsupported);
        case 'probe_failed':
          return RootSignalReport._(
            platform,
            RootSignalStatus.failed,
            signals: signals,
            failure: RootSignalFailure.probeFailed,
          );
      }
    }
    throw const FormatException('Invalid root signal response.');
  }
}
