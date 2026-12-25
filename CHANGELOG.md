# Changelog

## [0.2.0] — 2026-12-25

- Added `getSessionIntegrity` (40/40 contract operations) and excluded `/stream` and `/integrity` from `BardiyaRetryPolicy.shouldUseReadPlane`.
- Applied `BardiyaOptions.timeout` to both `URLSessionConfiguration` and `URLRequest` via `BardiyaURLSessionRequestBuilderFactory` + `BardiyaInterceptor`.
- Widened `Route.geometry` (`JSONValue?`) and updated `BardiyaMaps.routeCoordinates`; added `URLProtocol`-backed `TransportMockTests`.

## [0.1.0] — 2026-11-29

- Generated from the shared public contract `1.1.0` (39 operations).
- Swift 6, async/await, typed `BardiyaError`, zero external dependencies.
- Maps credential (`X-API-Key`) and Tracking credential
  (`Authorization: Bearer`) are separate and never mixed.
- Tracking reads routed to the read plane.
- Retries only safe-to-repeat operations, honouring `Retry-After` up to 30s.
- `TrackingStream` over a `URLSessionDataDelegate` with an incremental SSE
  parser, because swift-corelibs-foundation does not expose
  `URLSession.bytes(for:)`; this keeps the core buildable on Linux.
- `WebhookSignature` with a portable SHA-256/HMAC implementation and a
  300-second replay window.
- `IngestClient` for short-lived device-scoped ingest credentials.
- iOS helpers in `BardiyaMapUI`: permission-aware CoreLocation tracking and
  MapLibre style, camera, markers and route lines.
- Not published yet.

Changed:

- `HistoryPoint.event_id` is an integer (`tracking_location_events.id`, a
  PostgreSQL BIGINT) as of contract 1.1.0. Contract 1.0.0 declared it as a
  string while the server always returned a JSON number, so strict decoders
  rejected a populated history page.

Fixed:

- Tracking reads follow an explicit base URL when no read base URL is given,
  instead of silently using the production read host.
- Default `retryPostComputations` to `false` and require explicit opt-in even
  when `Idempotency-Key` is supplied (quota and Free Sandbox debits are not
  idempotent), fall back once from read-plane `409`/`429`
  `X-Billing-Plane: write` refusals, expose rate-limit metadata and
  `isPaymentRequired`/`isAuthError`/`isTerminalSandboxExhaustion` on
  `BardiyaError`, add `BardiyaClient.isDegradedDirections`, and allow 60s bounded
  future clock skew in `WebhookSignature`.
