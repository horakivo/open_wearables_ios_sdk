# Changelog

## 0.20.1

* **Pausing a dietary type also pauses `food`**: a food correlation carries dietary samples as its children, so it kept sending a paused type such as `dietaryWater`. The food query now waits while any dietary type is paused and continues from its anchor on resume.

## 0.20.0

Fork release rebased onto upstream `master` (upstream 0.16.0 plus its unreleased changes). The fork's own changes are unchanged; the round pipeline now also looks up food parents and workout routes before a round's payload is built.

* **Pausing `workoutRoute` or `food`**: workouts are sent without routes while `workoutRoute` is paused, and dietary samples are no longer held back for a paused `food` query.
* **Sync trigger values of the fork**: `syncNow()` reports `sync_now` and a sync started by `resumeTypes()` / `resyncTypes()` reports `type_control` in `X-Open-Wearables-Sync-Trigger`.

From upstream:

* **Sync attribution headers**: every `/sync` upload now carries `X-Open-Wearables-App-State` (`foreground` / `background`, read from `UIApplication` when the batch is built) and `X-Open-Wearables-Sync-Trigger` (what started the run: `healthkit_observer`, `bg_app_refresh`, `bg_processing`, `start`, `restore`, `resume`, `reset`, `foreground`, `unlock`, `network`). A 401 retry repeats the values of the attempt it replays. Open Wearables logs them as `app_state` and `sync_trigger` from the-momentum/open-wearables#1980; older servers ignore them.
* **Percentages on a 0-100 scale**: every value sent with unit `"%"` is now on a 0-100 scale, the same as the Android SDK. `HKUnit.percent()` returns a 0-1 fraction, and until now only `oxygenSaturation` was scaled, so the payload was inconsistent: SpO2 went out as `97`, but `bodyFatPercentage` as `0.304`, both labelled `"%"`. `walkingAsymmetryPercentage`, `walkingDoubleSupportPercentage` and the workout `weatherHumidity` statistic were also sent as fractions.

  > [!WARNING]
  > The LLIF backend stores the value as sent: body fat synced by SDK 0.19.1 and older is stored as a 0-1 fraction, from this version on as 0-100. The Best Life app reads a body fat value under 1 as a fraction, so both display correctly; other readers of the stored values see the two scales.
  >
  > Upstream note: **Requires Open Wearables 0.11.0 or later** (the-momentum/open-wearables#1986). Upgrade the Open Wearables backend **before** releasing an app built with this SDK version.
  >
  > Open Wearables 0.10.0 and older multiply Apple body fat and walking percentages by 100 again, so body fat `30.4` is stored as `3040`. Data stored that way is not corrected by a later backend upgrade.
  >
  > Open Wearables 0.11.0 and later keep converting payloads from older SDK versions, so apps that have not upgraded the SDK stay correct.

* **Apple sleeping wrist temperature** (#67): `appleSleepingWristTemperature` (iOS 16+) is now authorized and synced as a quantity sample in `degC`, so the overnight wrist-temperature record Apple Watch stores in the Health app reaches the backend instead of being invisible to the SDK. Only `bodyTemperature` (manual thermometer entries) existed in `HealthDataType` before, while the bedtime reading has its own HealthKit identifier. Because that identifier is iOS 16+ only, both temperature identifiers share a single unit path (`_isTemperatureQuantityType`) rather than living in the `case` lists of the unit switches. On iOS 15 the new case resolves to `nil` from `toHKSampleType()`, so authorization and sync skip it. Requires Open Wearables 0.11.0 or later (the-momentum/open-wearables#1971), which stores these samples as `skin_temperature`. Older versions accept them but store them as `body_temperature`, next to thermometer readings.
* **Device fields for third-party writes** (#71): records written to HealthKit by another app (e.g. Oura) no longer report the iPhone that relayed them. `deviceModel` now comes from the writer's `HKDevice.model` and is `null` when the writer attaches no device, and `deviceType` is no longer inferred from the relaying iPhone's `productType`. Apple's own sources (`com.apple.health.*`) still report `productType`. `deviceId` stays `null`, as HealthKit exposes no stable device identifier. Use with an Open Wearables release that includes the-momentum/open-wearables#1882. Older versions accept the upload, but a writer whose source was stored before Open Wearables 0.10.0 and has not synced since (no `source_app_id` yet) gets a second data source without a model, and its history stays on the old one. On 0.9.x and older this happens for every third-party writer. Open Wearables with #1882 drops the relaying iPhone's code at ingest, so older SDK versions keep working with it.
* **Workout routes**: new opt-in `HealthDataType.workoutRoute`. When it is requested together with `.workout`, each synced workout carries its `HKWorkoutRoute` GPS track in `workouts[].route` (`timestamp`, `latitude`, `longitude`, `altitudeM`, `horizontalAccuracyM`, `verticalAccuracyM`, `speedMps`, `courseDeg`) instead of `null`. Locations CoreLocation marks invalid (negative horizontal accuracy) are dropped; invalid altitude, speed or course are sent as `null`. While routes are tracked a round carries at most 5 workouts, so a full export doesn't pack 150+ routes (tens of MB) into one upload. Routes are read per round with a 10 s budget (less in the background); a workout whose route is missing, fails or is not read in time is sent with `route: null` and its route is not re-sent later. The type is authorized but never queried as records of its own. Apps that do not request it see no change and no new permission row. Requires Open Wearables 0.11.0 or later with `INGEST_WORKOUT_SAMPLES=true`, which stores the route as `latitude`, `longitude` and `elevation` time series. Older versions, or the flag off, accept the upload and drop the route.

## 0.19.1

* **`getSyncStatus()["syncState"]`**: `"running"` while a sync runs, otherwise `"idle"`. Same field as the Android SDK, which also reports `"scheduled"` and `"unknown"` for its WorkManager job; iOS has no job queue, so it never does.

## 0.19.0

* **Per-type pause / resume / resync**: `pauseTypes(types:)`, `resumeTypes(types:)`, `getPausedTypes()` and `resyncTypes(types:completion:)` (plus an `async` form) take `HealthDataType` raw values.
  - A paused type is skipped by every sync, including the initial export, and loses its observer and background delivery; its anchor is kept, so resume continues from it and picks up changes and deletions made meanwhile. A type without an anchor (paused before its first export finished) has its history read again on resume. Aliases pause together (`restingEnergy`/`basalEnergy`, `bloodOxygen`/`oxygenSaturation`); `bloodPressure` stands for its systolic and diastolic types.
  - The paused list is stored per user in the config suite, independent of the authorized types; it survives `resetAnchors()` and is cleared by `signOut()`.
  - `resyncTypes` drops the type's anchor and session progress, so the next sync reads its history again (bounded by `syncDaysBack`) as part of a `live` session, or inside the initial export when that export already finished the type. Paused, unknown and untracked types are ignored; before the initial export is done, types it has not finished are left to it. `resetAnchors()` cancels pending resyncs.
  - `getSyncStatus()` gains `pausedTypes` and `resyncingTypes`.
  - A sync run already in flight stops reading a type paused or resynced under it, drops it from the round it is about to upload (only a batch already on the wire can still carry it) and never saves that type's progress or anchor. A resume or resync during a run starts another sync once it ends.
* **`resetAnchors()` clears every type's anchor**, not only the currently tracked ones.

## 0.18.0

* **Breaking: `configure(endpoints:)` replaces `configure(host:tokenRefreshURL:)`**: the host app passes the exact sync, logs and (optional) token-refresh and disconnect URLs; `{user_id}` is the only substitution and the SDK adds no path of its own. Without `tokenRefresh` the SDK does not refresh tokens (API-key sign-in); without `disconnect` sign-out skips the server call. `configure` throws when an endpoint is not an absolute `http(s)` URL. The endpoints are persisted for background syncs; until the app calls `configure` once after upgrading, background syncs are skipped.

## 0.17.1

* **`syncNow(completion:)` restored**: upstream removed it in 0.14.0; the fork keeps it because the React Native wrapper and the host app use it to sync and refresh data when the app opens. It runs an incremental sync and returns immediately when a sync is already running.

## 0.17.0

Fork release on top of upstream 0.15.0. Published as the `OLHealthKitSDK` pod (module `OpenWearablesHealthSDK`).

* **Gzip request compression**: sync uploads are gzip-compressed (`Content-Encoding: gzip`), including the 401 retry.
* **Pipelined sync rounds**: the next round is read from HealthKit, serialized and compressed while the current one uploads. Durable progress is still committed only after a 2xx. Foreground rounds carry up to 8000 records (background rounds keep the 100-record chunk).
* **Sync timing logs**: per-round fetch / map / prep / send timings and total sync duration.
* **Full-export start log is fire-and-forget**: the round loop no longer waits for `/logs` (up to the 120s request timeout, which could burn a background window). The backend does not need the start event before the first `/sync` batch.
* **Server sync generation**: the `sync_generation` echoed on `/sync` responses is tracked per user; a change (server-side data reset) clears anchors and the session and restarts as a full export.
* **Workout sample types**: new `HealthDataType` cases `distanceSwimming`, `swimmingStrokeCount` and `runningSpeed` (iOS 16+). They sync as plain samples under their HealthKit identifiers with units `m`, `count`, `m/s`; on systems that predate an identifier the type resolves to `nil` and is skipped. Together with the running/cycling power, cadence and speed types from 0.15.0, the server binds these samples to the workout they fall in by time window + source and sums them on read, so the workout's own `distance` / `activeEnergyBurned` / `swimmingStrokeCount` statistics are no longer authoritative there (they are still sent).
* **Deletion propagation**: samples deleted from HealthKit are now reported to the server. The anchored queries used for incremental sync already receive `HKDeletedObject` tombstones; they were previously discarded. The sync payload's `data` object has a new `deleted` array of `{id, type}` entries (`id` = the deleted sample's UUID, `type` = the HK type identifier of the query that reported it). **Server contract**: for each tombstone, delete the stored record whose id equals `id` and any records whose `parentId` equals `id`. Matches the Android SDK 0.12.0 payload change.
  - Deletion-only pages now advance and persist the anchor correctly (previously a page containing only deletions was treated as "no data" and the tombstones were lost).
  - Page-termination check now counts samples + deletions, matching what the query `limit` actually bounds.
* **Full-export anchor baseline moved to export start**: the incremental anchor for each type is now captured *before* its first export page instead of at type completion. Anything written or deleted while a (possibly multi-hour) initial export runs is replayed by the first incremental sync — previously the completion-time baseline silently skipped mid-export writes and permanently lost tombstones for samples deleted during the export (including ones the export had already uploaded). Overlap re-delivery is absorbed by server upsert-by-id.

## 0.16.0

* **Heart rate recovery**: authorize and sync `heartRateRecoveryOneMinute` (iOS 16+) as a quantity sample — the same path as `heartRate` / `vo2Max`. Value is the one-minute post-workout HR drop in `bpm`. Apple Watch writes these after a recorded workout; they are not derived from raw heart-rate samples.
* **Remaining HealthKit dietary types** (#58): authorize and sync all 39 dietary quantity types, not just energy / carbs / protein / fat / water. They ride in `records[]` with the existing record shape; `type` is the HealthKit identifier (`HKQuantityTypeIdentifierDietarySodium`, …) and `unit` is the nutrition-label unit HealthKit accepts (Cal, g, mg, mcg, L). A HealthKit `food` correlation is also emitted as a `records[]` row (`HKCorrelationTypeIdentifierFood`, `value` 1, `unit` null, `parentId` null). Its dietary children set `parentId` to that food id. Food metadata uses `title` (from `HKFoodType`) and `mealType` when present. Loose dietary samples (no food parent) keep `parentId` null. Requires Open Wearables 0.10.0 or later (the-momentum/open-wearables#1674), which stores each food as a meal with its nutrients and loose dietary samples as time series. Older versions accept the upload but silently drop dietary samples and food rows, and because the SDK advances its anchor they are not resent after the backend is upgraded unless `resetAnchors()` is called.
* **HRV RMSSD**: authorize and sync `heartRateVariabilityRMSSD` (iOS 27+) as a quantity sample in milliseconds, next to the existing `heartRateVariabilitySDNN`. HealthKit reports it as `HKQuantityTypeIdentifierHeartRateVariabilityRMSSD`. The type is compiled only with the iOS 27 SDK (Xcode 27), so the package still builds with older Xcode versions; there, and on devices below iOS 27, `toHKSampleType()` returns `nil` and the type is skipped during authorization and sync. Requires Open Wearables 0.10.0 or later (the-momentum/open-wearables#1750). Older versions accept the upload but silently drop RMSSD samples, and because the SDK advances its anchor they are not resent after the backend is upgraded unless `resetAnchors()` is called.

## 0.15.0

* **Cycling power and cadence** (#44): authorize and sync `cyclingPower`, `cyclingCadence`, `cyclingSpeed`, and `cyclingFunctionalThresholdPower` (iOS 17+) as quantity samples — the same path as `heartRate` / `runningPower` — so Bluetooth power-meter timeseries and Apple Watch cycling workouts actually reach the backend. Workout-level averages for power, cadence and speed are populated from `HKWorkout` statistics.
* **Running dynamics** (#13): authorize and sync `runningPower`, `runningVerticalOscillation`, and `runningGroundContactTime` (iOS 16+) as quantity samples — the same path as `heartRate` — so workout-level averages and per-sample timeseries actually reach the backend. Workout `laps` are now populated from `HKWorkout.workoutEvents` (lap / segment / marker) instead of always `null`.
* **Background token refresh after relaunch** (#18): restore the persisted host on SDK `init` and fall back to it in `apiBaseUrl`, so a HealthKit / `BGTask` / background `URLSession` cold start can refresh an expired session before the host app calls `configure(host:)` again.
* **Configurable token-refresh URL**: `configure(host:tokenRefreshURL:)` accepts an optional absolute refresh endpoint for deployments whose auth/mint server is not the sync host. Omitted or blank keeps `{host}/api/v1/token/refresh`. The override is persisted so a background `BGTask` in a fresh process can refresh before `configure` runs again. Request/response contract is unchanged (`POST {"refresh_token"}` → `{"access_token","refresh_token"}`).
* **Fixed sync cancellation races** (#26): `cancelSync()` used to set its cancel flag, clear `isSyncing` and reset the flag synchronously, so a running loop could miss the whole cancellation window while a second sync started on top of it. Runs are now identified by a generation counter, the flag is never reset behind a live run, and the slot is released only when the loop actually unwinds (with a 60s takeover for a wedged run).
* **Cancellation no longer kills unrelated requests** (#26): sync uploads are tracked individually and cancelled by identity, instead of cancelling every task on the shared foreground session — which also aborted token refreshes (surfacing as `.networkError`) and telemetry.
* **No more duplicate replays from the outbox** (#27): the sync path no longer writes outbox items. They carried no anchors and no progress deltas, so a successful replay re-sent records that `SyncState` had already counted. `SyncState` is now the single source of resumable progress; leftover items from older versions are still drained and cleaned up.
* **Background chunk size is decided by app state** (#24): observer-driven syncs, unlock resumes and network resumes ran with the 2000-record foreground chunk (~1.3 MB) while the app was in the background. The chunk size is now re-evaluated every round from the actual app state.
* **Lower peak memory per upload** (#28): the payload is no longer written to disk and read back before being sent, and `logPayloadSummary` no longer re-parses the whole payload when logging is disabled (the default in release builds).
* **Upload failures are visible** (#29): `NSURLErrorCancelled` is no longer suppressed. Every upload now records request id, declared bytes, `countOfBytesSent` against `countOfBytesExpectedToSend`, HTTP status, error domain/code and, for a cancellation, whether it came from `cancelSync()`, background expiration or the system. Failures are logged at a level that survives release builds.
* **Request attribution headers** (#30): every SDK request now sends `X-Open-Wearables-SDK-Version`, `X-Open-Wearables-SDK-Platform`, a `User-Agent` with SDK version, iOS version and device model, and a per-request `X-Request-Id` (reused across a 401 retry). Outbox uploads also send `X-Open-Wearables-Outbox-Item`.
* **Removed the manual `Content-Length` header** (#32), which is reserved and managed by Foundation, and the unused `bufferLock` (#33).
* **Dropped the unused legacy serializer** (#28): `serializeCombined` and the five mappers only it called (`_mapWorkout`, `_mapQuantity`, `_mapCategory`, `_mapSleep`, `_mapCorrelation`) had no call sites and duplicated the `*Efficient` variants that actually run. `serializeCombinedStreaming` is renamed to `buildCombinedPayload`, because it never streamed: the payload is built as a dictionary tree and serialized in one piece. Peak memory is bounded by round size instead - background rounds carry 100 records (~65 KB) since #24, and 2000-record rounds only run in the foreground.
* **Background `URLSession` scope is now explicit** (#25): the legacy per-type path that fed it (`syncType` / `enqueueBackgroundUpload`) is gone and the sync path no longer writes outbox items, so the session exists only to drain leftovers from installs that upgraded from an earlier version. Removed the `newPath` / `ensureOutboxDir` helpers that nothing called, and documented that `setBackgroundCompletionHandler` is never invoked once those leftovers are drained. Sync uploads stay on the foreground session: an interrupted round costs rebuilt work, not lost data, because `SyncState` only advances on a 2xx.
* **HTTP 4xx no longer advances sync progress**: a 400 (including the production `ClientDisconnect`) fails the chunk so cursors stay put and the next wake rebuilds the payload. Cancelled or superseded sync generations do not write `SyncState`. Late outbox callbacks after `signOut` are ignored.
* **Sync session tracking** (#41): every `/sync` batch now carries `syncSessionId` and `syncType` (`historical` | `live`), and every `/logs` body carries the same `syncSessionId`. The id lives on `SyncState` so a resume after process death stays on one backend `SyncRun` instead of looking like a new export. A state file written before the field existed still loads; the next attribution fills the id in. `syncType` stays off the logs body because that schema does not accept it yet.
* **`signOut()` tells the backend the user disconnected** (#39): it used to clear local state and nothing else, so the connection stayed `active` with a `last_synced_at` that never moved again and was indistinguishable from a healthy one. It now sends `DELETE {apiBaseUrl}/users/{userId}/connections/apple` before any credential is cleared. Best effort with a 10s timeout: the task is not registered as a sync upload, so the `cancelSync()` inside `signOut` does not cancel it, and a network error, timeout or rejection still signs the user out locally. Nothing is sent when there is no session, and `signOut()` keeps its synchronous signature, so the Flutter and React Native wrappers need no changes. Revoked HealthKit permission and app deletion still cannot be reported.
* **Test coverage for uploads, cancellation and the outbox drain** (#34): none of this was reachable from a test before. An XCTest bundle has no keychain access group, so the SDK could never hold a credential and every authenticated path bailed out early; the state directories were also hardcoded to Application Support, so a test would have read and deleted the host app's state. Two internal seams fix that — `stateDirectoryOverride` redirects the outbox and `SyncState` directories, and `OpenWearablesHealthSdkKeychain.volatileStore` swaps the Keychain for an in-memory store. Both are nil in production. With those in place there are now 16 tests over the combined upload (2xx advances, 4xx / 5xx / transport failures do not, a 401 refreshes once and replays the chunk under the same request id, a rejected refresh surfaces `onAuthError`, a cancelled run never reports success), the run-generation rules (no second run on a live slot, cancel keeps the slot until the loop unwinds, a superseded run cannot release it, cancellation spares untracked requests), and the drain of pre-0.14 leftovers (stale items dropped, orphaned metadata cleaned up, fresh items and overlapping passes skipped).

## 0.14.0

* **Fixed full export poisoning**: when the first upload of a full export failed (offline, backend down, app killed), subsequent triggers overwrote the session as incremental without anchors — causing an infinite re-upload loop of old data. Full-export mode is now sticky until completed; already-poisoned devices self-heal.
* **Fixed anchor loss on capture errors**: anchor capture silently swallowed errors (e.g. locked device) and ignored deleted objects in pagination, marking types as complete with a missing/stale anchor. Errors now pause sync; deleted objects count toward query limits.
* **Hardened outbox retries**: retries moved from parallel foreground requests to a serialized background `URLSession` (survives app kill, 1 connection per host). Payloads are preserved on transient failures, dropped on 4xx, expired after 7 days.
* **Background time management**: sync pauses before background time runs out instead of getting killed mid-upload. New `didBecomeActive` observer resumes sync immediately when the app returns to foreground.
* **New `getSyncStatus()` fields**: `initialExportDone` (Bool) and `isSyncing` (Bool) — allows apps to show progress UI during the initial historical export.
* **Removed dead code**: legacy per-type sync path (`syncType`, `enqueueBackgroundUpload`, `chunkSize`).

## 0.13.0

* **Sync telemetry**: new `/logs` endpoint integration for initial full sync diagnostics.
  - `historical_data_sync_start` event sent before the first payload with per-type record counts, time range, and device state.
  - `historical_data_type_sync_end` event sent per data type as each completes (fire-and-forget), with record count, duration, success status, and device state snapshot.
  - Device state includes battery level/state, thermal state, low power mode, RAM usage, and foreground/background task type.
  - Types with zero records are excluded from end events.
  - Start event is sent for both fresh and resumed full exports.

## 0.12.0

* **Source device name**: added `name` field to the source object in health data payloads, providing human-readable device identification alongside existing device metadata.

## 0.11.0

* **Smarter token refresh error handling**: token refresh failures are now classified as either `authFailure` (refresh token rejected with 401/403) or `networkError` (timeout, DNS, 5xx). Only genuine auth failures trigger user disconnect — transient network errors during refresh no longer force sign-out, allowing the SDK's retry mechanism to recover automatically.

## 0.10.0

* **Combined payloads**: all health data types are now merged into a single payload per sync round instead of separate requests per type.
* **Interleaved sync**: data is fetched round-robin across all types (newest to oldest) instead of sequentially type-by-type.
* **Streaming JSON serialization**: payloads are serialized directly to the network stream, reducing memory usage from O(n) to O(depth).
* **Token refresh fix**: fixed stale credential being reused across sync rounds after a token refresh — credential is now read fresh from Keychain before each upload.
* **Bearer prefix normalization**: access tokens returned by the refresh endpoint without the `Bearer ` prefix are now handled correctly.
* **Sign-out reliability**: `signOut()` now guarantees state cleanup even if the native call throws.
* **Cleaned up logging**: removed verbose debug logs and all token/credential values from log output. Logs now show only essential sync lifecycle events, payload summaries, and HTTP statuses.

## 0.9.0

* Initial tracked release.
