# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

## [3.3.3] - 2026-12-30

- Raise `DebugBundleEvidencePerformanceTests` `requestTimeout` to `60`s (matching `flushTimeout` cap) to avoid 30s timeout flakes on slower macOS 15 CI simulators, with diagnostic failure output.

## [3.3.2] - 2026-12-30

- Use supplied `bounded.stackTrace` (instead of replay worker `Thread.callStackSymbols`) for `payload.stack` in `captureRuntimeReport`.
- Replace regex stack-frame parsing in `DebugBundleExceptionEvidence.parsedFunction` with a linear `O(n)` UTF-8 byte scanner supporting binary/module names with spaces without backtracking.

## [3.3.1] - 2026-12-25

- Fall back to `host_statistics64` available-memory reporting on iOS Simulator when `os_proc_available_memory()` returns `0`.

## [3.3.0] - 2026-12-25

- Expand telemetry privacy redaction to cover acronym keys, database/broker connection strings, provider tokens, Slack/Discord webhook URLs, PEM private keys, SSNs, and percent-encoded text aligned with the shared privacy conformance corpus.
- Replace continuous periodic flush loops with on-demand delayed flush scheduling, add `dispose()` lifecycle cleanup, capture `memory_warning` breadcrumbs with available-memory reporting, and offload runtime/crash-replay work onto the delivery queue.

## [3.2.1] - 2026-12-13

- Redact security source secrets and reference keys in telemetry. Match DebugBundle token prefixes case-sensitively.

## [3.2.0] - 2026-11-25

- Apply exact-key privacy to native capture, runtime evidence, and crash reporting while preserving validated protocol fields.

## [3.1.5] - 2026-11-15

- Keep only bounded safe protocol codes in local rejection diagnostics, excluding credential-shaped strings; preserve original acknowledgement, queue and retry decisions.

- Preserve invalid-return fallback when optional evidence is both malformed and oversized; cover mixed evidence fields with the shared hook-budget corpus.

- Preserve application `beforeSend` redaction when optional exception evidence exceeds the combined 32 KiB UTF-8 JSON limit. Reduce optional evidence before invalid-return fallback, retain the replacement primary and ordinary custom context, and remove a related typed reference. Exact-boundary and malformed-return regressions cover the unchanged receiving contract.


## [3.1.4] - 2026-11-15

- Align installation, initialization, integrations, first-event verification and configuration documentation with the shared SDK pattern. Keep credentials, delivery modes and runtime lifecycle requirements explicit.
- Runtime APIs and capture behavior are unchanged; this patch updates distributed documentation and package version metadata.


## [3.1.3] - 2026-11-09

- Redact standalone organisation invitation and ownership-transfer credentials from free text before retention or transport, using the shared 27-case privacy corpus. Preserve capture APIs, event schemas and supported platform floors.
- Existing installations adopt this protection when explicitly upgraded.

## [3.1.2] - 2026-11-06

- Qualify immutable Git-tag delivery through SPM and CocoaPods without requiring a new Trunk catalogue entry. Trunk remains an explicit independent publishing channel; existing published pods stay available.

- Make local source-artifact manifests accept explicit current qualification receipts instead of hard-coded historical temporary logs.

- Preserve native SwiftLog Error/NSError underlying-cause evidence in error records through exception capture. Older metadata-only logger APIs retain their existing limitations.
- Existing event schemas remain compatible; complete exception inputs may create new future fingerprints. Consumer installations require an explicit upgrade.

## [3.1.1] - 2026-11-01

- Enforce native reply deadlines and caller cancellation without waiting for a delayed Foundation cancellation callback. Keep response byte/encoding bounds and cancel the losing read; body encoding shares the same request deadline. Regression tests include a native callback that deliberately ignores cancellation.
- Supersede the tagged 3.1.0 attempt whose CocoaPods publication was stopped by the older-simulator deadline regression. Existing tags remain immutable.

- Restore actual Swift5.10 compatibility in the logging adapter; retain the modern SwiftLog event overload on Swift6.2+ and declare its existing swift-log1.12.0 minimum explicitly.
- Add negotiated bounded NSError cause evidence, explicit recovery observations, operation scopes and complete canonical bridge preservation, retaining legacy stacks/grouping and capture signatures.
- Validate full owned hook candidates, apply privacy/final policy again and reduce optional evidence on proof loss without restoring pre-hook fields.
- Bound native response/request bytes and shared flush deadlines; retain sender/store snapshot ownership through partitioned delivery, partial ACK and retries.
- Protect native crash storage, preserve saved time/origin/identity and keep default replay until proven durable handoff; retain explicit legacy reporter callbacks.
- Include Objective-C implementations in the unchanged per-file coverage gate. See [3.1 guidance](MIGRATION-3.1.md).

## [3.0.1] - 2026-09-26

### Fixed

- Reject overflowing acknowledgement counts without trapping; honor retry hints after partial/malformed acknowledgements and accept HTTP-date headers.
- Reject nonfinite HTTP/custom retry hints and use finite fallback backoff, preserving retained events and recovery. Numeric hints remain capped at five minutes.
- Align the CocoaPods installation example with the published 3.x SDK family.

## [3.0.0] - 2026-09-25

### Changed

- **Major timing change:** capture admits privacy-safe bounded events and returns before `beforeSend` or disk access. A coalesced serial worker handles hooks, final policy/privacy, offline recovery and persistence. See [MIGRATION-3.0.md](MIGRATION-3.0.md).
- Count pending work, persistence snapshots and in-flight sends against one priority-aware event/byte limit. Full queues drop lower-priority/new events and emit bounded pressure summaries; active snapshots cannot be evicted.
- Bound flush/config waits without replacing a stuck sender, and cap suppression fingerprints and per-fingerprint timestamp history.
- Move device metadata/custom reference-error projection onto the same worker; never invoke arbitrary caller descriptions, reflection, custom value-error accessors or SwiftLog formatters. Preserve standard NSError, crash replay and Objective-C exception messages through primitive snapshots; unsupported custom details have explicit fallback text.

- Reconcile delivery acknowledgements using sent event identities so queue overflow during a send cannot delete newer unsent events or shift retryable acknowledgement indices.

- Reject logs below the effective local and remote level before context construction, privacy scanning, or invoking `beforeSend`. The hook is no longer called for logs rejected by policy.
- Gate CocoaPods publication on the iOS simulator test suite and iOS 15 deployment-target compilation, matching the existing CI lanes.

## [2.0.0] - 2026-09-21

### Security

- Enforce `telemetry-privacy-v1` before and after capture hooks, during file-queue recovery, and before buffered transport. Unsafe historical records are withheld while valid remote probe activation remains compatible.

## [1.3.0] - 2026-09-12

### Changed

- License first-party SDK code under Apache-2.0 and ship consistent package licensing metadata and license text.

## 1.2.0 - 2026-07-28

- Emit canonical closed mobile event envelopes through the direct `{events}` ingestion wrapper.
- Reconcile ingestion acknowledgements per event so retryable rejections remain queued, terminal rejections are removed deliberately, and rejected-only batches do not update delivery health.
- Added the universal `beforeSend` hook, canonical external-event capture for React Native, and object wrapping for scalar/list probe values.
- Added shared-schema wire-contract coverage plus clean SPM and CocoaPods consumer delivery smokes.
- Accept both whole-second and fractional-second ISO-8601 timestamps at connected event boundaries so standard JavaScript `Date.toISOString()` events are not rejected before queueing.
- Prepare the coordinated `1.2.0` source line and enforce at least 80% line coverage for every executable production source file.

## 1.1.0

- Added path-scoped immediate client-error promotion while retaining context-only handling for unpromoted client errors.

## 1.0.0

- Declared the Swift iOS package line stable.
