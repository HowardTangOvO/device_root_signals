# Device Root Signals

A Flutter plugin that observes local indicators of Android root and iOS jailbreak.
This experimental prerelease has no measured physical-device coverage. A report
with no evidence does not establish that a device is clean. Modified systems can
hide signals, and legitimate system configurations can produce some of them.

## Setup

Add `device_root_signals: 0.1.0-dev.1` to your Flutter app's dependencies.
The package requires Flutter 3.44+ and Dart 3.12+. The Android library uses
compile SDK 36 and Java 17, with a minimum of API 24. AGP 9 with built-in Kotlin
in a Flutter host requires Flutter 3.47+. On Flutter 3.44, use Flutter's
documented Kotlin compatibility mode. The iOS deployment target is 15.0.
Flutter's default Swift Package Manager integration and CocoaPods are supported.

## Check once

```dart
import 'package:device_root_signals/device_root_signals.dart';

final report = await const DeviceRootSignals().check(
  deadline: const Duration(milliseconds: 750),
);
```

| Status | Meaning |
| --- | --- |
| `evidenceFound` | The checks completed and returned one or more evidence signals. |
| `noEvidence` | The checks completed without evidence. Weak observations can still be present. |
| `unsupported` | The checks are unavailable on this host, including iOS simulators, iOS apps on Mac, web, and desktop. |
| `failed` | The request failed. A typed `failure` gives the reason. A native probe failure can retain evidence and observations from successful probes. |

The deadline defaults to one second and accepts a positive duration up to five
seconds. It bounds the Dart wait while the isolate is responsive. If a native
check runs past the deadline, it may still finish in the background and its reply
is discarded. Each call starts a check. Call from the app's Flutter isolate
after Flutter initializes its platform bindings. For iOS apps running in
visionOS compatibility mode, the plugin reports `unsupported` when built with
Xcode 26.4 or later and running on visionOS 26.1 or later. Earlier environments
may present themselves as iPadOS to the plugin.

## Signals

`report.evidence` contains moderate and strong signals. `report.observations`
contains weak observations. The string IDs below are stable and available
through `RootSignalKind.id`.

| ID | Strength | What was observed |
| --- | --- | --- |
| `android.effective_root` | Strong | The app process reported an effective UID of zero. |
| `android.su_executable` | Moderate | On a `user` build, a fixed system path resolved to a root-owned regular `su` file that the process could access as executable. The file is never executed. |
| `android.system_writable` | Moderate | An OS access query reported write permission to `/system`. No write was attempted. |
| `android.engineering_build` | Weak | Android reported an `eng` or `userdebug` build. |
| `android.test_keys` | Weak | Android reported the `test-keys` build tag. |
| `android.non_production_su` | Weak | An executable system `su` was visible on a build whose type was other than `user`. |
| `ios.effective_root` | Strong | The app process reported an effective UID of zero. |
| `ios.bootstrap_visible` | Moderate | An existence query resolved the rootless bootstrap location or a legacy jailbreak artifact. Both locations map to the same signal. |
| `ios.restricted_directory_accessible` | Moderate | An OS access query reported read and search permission on the root user's home directory. No contents were read. |

Strength describes the observation's directness. It is not a probability or a
score. Root credentials and access checks can reflect the same privilege
change. Android engineering builds can ship `su`, and jailbreak environments
can expose both a bootstrap and unexpected directory access. Even multiple weak
observations leave the report at `noEvidence` unless actual evidence is present.
Absent, inaccessible or hidden markers do not contribute evidence. These are
local signals and applications decide how to interpret them.

The plugin checks a fixed set of paths off the platform main threads. It does
not write files, launch subprocesses, request elevated privileges or
permissions, query installed apps, collect telemetry, or use a network
connection. Reports contain stable IDs and typed outcomes without raw probe
values.

## Example

The [example](example/lib/main.dart) displays a report on demand. To add
generated Android and iOS host projects, run these commands from this
repository's `example/` directory:

```sh
flutter create --empty --platforms=android,ios --no-pub .
flutter pub get
```

Set the generated iOS host's deployment target to at least iOS 15.0.

## Method references

- [OWASP MASWE-0051](https://mas.owasp.org/MASWE/MASVS-RESILIENCE/MASWE-0051/) and [OWASP jailbreak detection overview](https://mas.owasp.org/MASTG-KNOW-0084/)
- [Android system APIs](https://developer.android.com/reference/android/system/Os) and [Android build variants](https://source.android.com/docs/setup/create/new-device#build-variants)
- [Apple platform runtime security](https://support.apple.com/guide/security/security-of-runtime-process-sec15bfe098e/web), [Darwin access queries](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man2/access.2.html), and [Apple's required-reason API list](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)
- [Flutter's built-in Kotlin migration for plugin authors](https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors)
