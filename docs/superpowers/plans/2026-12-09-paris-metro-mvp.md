# Paris Metro MVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal** Make a SwiftUI map that records and visualizes Paris Métro rides by adjacent-station segment.

**Architecture** Keep `Network.infer` as the offline inference entry point and let `Recorder` own capture. Persist the selected candidate for each ride and derive a map snapshot from the current ledger and the selected period. Keep SwiftUI selection and the map camera local to the map view.

**Tech stack** SwiftUI, Core Location, LocoKit, SwiftPM, XcodeGen, XCTest, bundled IDFM GTFS data.

**Specs** [MVP scope](../specs/2026-12-09-paris-metro-mvp-design.md) and [SwiftUI page design](../specs/2026-12-09-paris-metro-swiftui-design.md).

## Global constraints

- Keep the iOS 17 deployment floor. Build with an iOS 26+ SDK for Liquid Glass, then check the runtime fallback on iOS 17 or 18. Verify the SDK used by CI and xtool before changing either build configuration.
- Keep the existing repository's `Network`, `Ride`, `Candidate`, demo playback, importer, and capture files where their existing contracts still fit. Keep legacy test traces accessible. The product ledger begins separately and stays local.
- Product map includes Paris Métro, direct routes and up to one same-station transfer, and counts only auto-recorded or user-confirmed candidates. Default period is the most recent 30 Paris calendar days including today.
- Use geographic IDFM line traces for the map. Reference MetroScope Liquid Atlas at `d44b53cc384acf4993287d24f179dde2cd630a0d4d65b0b3644b1210c73cc880` for visual hierarchy and the projected preview, and keep IDFM attribution in the offline map.
- Ship the test build before field validation. Enable automatic counting for pilot users only after the field gate passes.

## Review focus

- A Paris midnight or daylight-saving change shifts the time window by calendar date, with inclusion based on the ride end.
- An invalid candidate or overlapping line does not credit a different rail segment.
- A recording interruption cannot bridge two sessions, and a reopened app reflects actual authorization.
- A failed local write leaves the previous ride and map count intact and visible.
- Tap ambiguity, maximum Dynamic Type, and VoiceOver still let people reach the correct segment and read the count.

### Task 1. Ride ledger and segment statistics

**Files** `App/Inference.swift`, new `App/RideLedger.swift`, new `App/SegmentStatistics.swift`, new `Tests/RideLedgerTests.swift`, new `Tests/SegmentStatisticsTests.swift`.

**Interfaces** `RideEntry` stores a stable `Ride` identifier, the underlying `Ride`, and the selected candidate index and source when counted. `RideLedger.upsert(_ entry: RideEntry) throws` and `RideLedger.delete(id: UUID) throws` publish changes after an atomic save. `SegmentKey` is `Hashable` and contains the line and sorted endpoint IDs. `SegmentStatistics.counts(entries: [RideEntry], network: Network, period: RidePeriod, now: Date) -> [SegmentKey: Int]` uses an injected evaluation time and the `Europe/Paris` calendar. `SegmentStatistics.directedCounts` uses the same inputs and returns counts by line and ordered endpoint IDs for paths whose geometry differs by direction. `RidePeriod` defines seven days, thirty days, and all.

- [ ] Add XCTest cases for `1 / 2 / 2` and `1 / 3 / 3`, reverse direction, one transfer, shared endpoints on separate lines, duplicate ride IDs, and a pending ride. For one forward and two reverse rides, assert a segment detail count of `3` and directional map counts of `1` and `2`. Add a case for a ride straddling a Paris midnight and a daylight-saving boundary. In `RideLedgerTests`, assert that a failed write preserves the last published record, and that edit/delete results survive reconstruction from disk.
- [ ] Run the targeted tests with `xcodebuild test -project MetroLab.xcodeproj -scheme MetroLab -destination 'platform=iOS Simulator,name=<installed iPhone>' -only-testing:MetroLabTests/SegmentStatisticsTests -only-testing:MetroLabTests/RideLedgerTests` after generation with `xcodegen generate`. Confirm they fail before implementation.
- [ ] Implement the ledger and statistics. Pair each adjacent station pair with its corresponding candidate line and validate against the graph before counting the candidate. Treat malformed candidates as uncountable. Give each valid key at most one increment per ride. Keep the product file separate from `rides.json` and `samples.ndjson` used by the tech test.
- [ ] Rerun the same tests and the existing `InferenceTests`. Commit the ledger and statistics changes.

### Task 2. Capture and diagnostics

**Files** `App/MetroLab.swift`, new `App/DiagnosticView.swift`, `Tests/InferenceTests.swift`, `README.md`. Build settings and workflow only if SDK verification requires it.

**Interfaces** Extend the existing `Recorder` with an observable capture state and the ledger. Capture state distinguishes stopped, waiting for permission, actively collecting, and blocked. Keep `toggle()` and `simulate()` as existing entry points. Add a small session transition test seam that consumes `Point` values and can reset the previous point independently of Core Location.

- [ ] Add tests showing stop/resume invalidates the previous point, denied permission does not report active capture, the Gate-off configuration keeps inferred routes pending, and demo replay has no product ledger effect. Run the tests and confirm the new behavior is missing.
- [ ] Persist capture intent and re-evaluate location and motion permissions on activation and when returning from Settings. Restore only when eligible. Preserve the existing gap and inference thresholds for calibration. Write product entries through the ledger and retain diagnostics sample export through an explicit test-build entry. Verify both bundled full network and demo resources with their existing load paths.
- [ ] Run the new tests and existing simulator test suite. Run `python3 import_gtfs.py <IDFM archive>` against real feed input and verify the resulting build can load routes offline. Check xtool and XcodeGen build paths. Commit capture and diagnostics changes.

### Task 3. Geographic map resources

**Files** `import_gtfs.py`, new `scripts/import_metro_geometry.py`, new `App/MetroMapGeometry.swift`, generated `App/Resources/metro-geometry.json`, and geometry validation fixtures and tests under `Tests/`.

**Interfaces** `MetroMapGeometry` holds each numbered line's basemap polylines, the projection bounds, and a geometry lookup keyed by the same line and station identifiers used by `Network`. Preserve direction for separately mapped loop passages. The detail and segment list use the existing bidirectional `SegmentKey` count.

- [ ] Validate that the bundled geometry covers 1–14, 3bis and 7bis with nonempty valid coordinates in a shared projection. Verify that métro only is imported, and assets include IDFM dataset links, source versions, and Licence Ouverte 2.0.
- [ ] Align official geographic traces to the corresponding GTFS station pairs during import. Match track by line and station occurrence along a valid GTFS trip sequence. Validate branch fixtures on lines 7 and 13, one-way paths on 7bis and 10, and the 14 Gare de Lyon → Bercy pair. Check that ambiguous or missing matches are reported and that no track highlight is generated for those pairs. The underlying counts remain available in the segment list.
- [ ] Load and draw the offline basemap with empty ride data, then verify the outlet branches and Orly endpoint are inside the default viewport. Exercise the missing GTFS and missing geometry cases independently. Commit the geometry integration and its repeatable importer.

### Task 4. SwiftUI screens

**Files** `App/MetroLab.swift`, new `App/MetroMapView.swift`, `App/SegmentDetailView.swift`, `App/RideHistoryView.swift`, `App/RideDetailView.swift`, and `App/RecordingSettingsView.swift`.

**Interfaces** `MetroMapView` accepts the network, `MetroMapGeometry`, selected period, and per-segment snapshot from `SegmentStatistics`. It presents one `SegmentKey` at a time. `RideHistoryView` and `RideDetailView` observe ledger state and use the same `upsert` and `delete` operations that capture uses.

- [ ] Build the two-tab shell, map drawing and transforms, period `Menu`, accessible segment list, line picker, and selected segment sheet. Use the same IDFM polylines for drawing and hit testing, expose matching parallel line choices, and preserve the camera when changing filters. Apply the design's broken, solid and bright-core strokes, and check a known three-segment fixture and real 14 Gare de Lyon → Bercy geometry against the expected counts.
- [ ] Build date-grouped history, candidate selection, deletion, record settings and permission views. Exercise the sequence from pending → confirmed → amended → deleted and verify the map reflects each action. Exercise no candidates, missing GTFS, an empty period, and permission denial. The diagnostic replay is isolated from map data.
- [ ] Use iOS 26+ system glass for tabs and sheets, and gate `.glass` for the map reset control with `#available`. Verify UI on both the Liquid Glass system and iOS 17–18 fallback. Check a small iPhone, maximum Dynamic Type, landscape, light and dark modes, VoiceOver, Reduce Transparency, and Reduce Motion. Confirm the segment list exposes overlapping lines and actual counts without pinch gestures. Commit the screens.

### Task 5. Paris field gate

**Files** `README.md`, with the physical test matrix and calibration result. Keep coordinate logs in local diagnostic exports.

- [ ] Build the USB test app and verify capture after locking, wake, stopping, and restarting. In Paris run 8 direct rides and 4 one-transfer rides, 2 bus trips and 2 walks near métro entrances, plus the boundary cases in the MVP spec. Record stations, lines, times and inference outcomes alongside the diagnostic output.
- [ ] Compare two-hour capture and baseline battery observations on the same device under similar use. Report model, OS, and battery change.
- [ ] Calibrate the automatic record gate using field evidence and verify it on independent runs. Release it to pilot users only after at least 9 of 12 rides are auto-recorded correctly, at least 2 are transfer rides, and there are zero automatic route errors or false positives in the prescribed negative cases. Keep the test build available while the field gate is pending.
