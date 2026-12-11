## 0.1.0-dev.3

- Runs independent iOS jailbreak probes in parallel while preserving signal order and error handling.

## 0.1.0-dev.2

- Adds Android evidence from bounded Magisk mount records, executable root-tool metadata, and set-user-ID system `su` metadata.
- Adds paired iOS bootstrap evidence from rootless package tooling and launch daemon or manager markers, and from legacy Cydia with package tooling, independently of root home access.
- Keeps the existing signal IDs and the one-shot report API. Physical device coverage is unmeasured.

## 0.1.0-dev.1

- Initial experimental release with typed, one-shot Android root and iOS jailbreak reports.
- Distinguishes evidence, weak observations, unsupported hosts, and failures.
- Supports Flutter Swift Package Manager and CocoaPods integration on iOS.
- Physical device coverage is unmeasured.
