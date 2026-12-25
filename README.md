# Bardiya Map Swift SDK

Official Swift client for the Bardiya Map API: Places, Geocoding, Directions,
Distance Matrix, Address Validation, map style and tiles, Tracking, location
history, Realtime (SSE) and webhooks.

- 40 of 40 published contract operations (including `getSessionIntegrity`).
- Swift 6 language mode, zero external dependencies, `async`/`await` with typed
  errors.
- Two credential families kept apart (`X-API-Key` for maps, `Authorization:
  Bearer` for tracking).
- Tracking reads routed to the read plane automatically.
- Typed `BardiyaError` with envelope parsing, request id and `Retry-After`.
- Retries only safe-to-repeat operations; a write is never replayed.
- Webhook signature verification (portable SHA-256/HMAC, no CryptoKit needed).
- iOS helpers in a separate package: permission-aware CoreLocation tracking and
  MapLibre.

**Status: published.** Swift Package Manager resolves the package from the
public mirror repository (`0.2.0` release train). CocoaPods is not used.

## Qualification

| Surface | Evidence |
|---|---|
| Core package on Linux | `swift test` in CI (`swift:6.1`) |
| Core package on Apple platforms | UNKNOWN until a macOS/Xcode CI job runs |
| `BardiyaMapLocation`, `BardiyaMapUI` | UNKNOWN: need an iOS build with MapLibre |

The core package imports only Foundation and `FoundationNetworking`, so the Linux
run exercises the same code. The UI package needs MapLibre's iOS binary
framework and cannot be built on Linux.

An **uncompiled, unexecuted** [native UIKit sample](Examples/NativeUIKit/README.md)
now includes a checked-in Xcode project/shared scheme, offline synthetic style,
foreground location controls and native XCTest/UI tests. Qualification remains
**BLOCKED pending an authorized Mac**; preparation/static checks are not iOS
build or rendering evidence.

## Install

Add the package:

```swift
.package(url: "https://github.com/EngMohamed05/bardiya-swift", from: "0.2.0")
```

and depend on the `BardiyaMap` product:

```swift
.target(name: "App", dependencies: [.product(name: "BardiyaMap", package: "bardiya-swift")])
```

Swift Package Manager derives the package identity from the repository name, so
the `package:` value is `bardiya-swift`.

The iOS helper package (`BardiyaMapLocation`, `BardiyaMapUI`) is not distributed
publicly yet: it depends on MapLibre's iOS binary framework and has never been
compiled with Xcode. It ships in the SDK source tree only.

## Quickstart

```swift
import BardiyaMap

let client = BardiyaClient { options in
    options.mapsAPIKey = ProcessInfo.processInfo.environment["BARDIYA_MAPS_KEY"]
    options.trackingAPIKey = ProcessInfo.processInfo.environment["BARDIYA_TRACKING_KEY"]
}

let places = try await client.searchPlaces(
    q: "coffee",
    latitude: 30.0444,
    longitude: 31.2357,
    limit: 5
)
print(places.count)
```

Every failure is a `BardiyaError` with `statusCode`, `code`, `requestId`,
`details`, `retryAfterSeconds` and `isRetryable`.

`directions`, `distanceMatrix` and `validateAddress` accept an optional
`idempotencyKey:`. A chargeable POST retries only when `retryPostComputations`
is enabled and a key is present, and only after an ambiguous transport failure;
an HTTP error response is final. The server-side idempotency ledger is
flag-gated off in production, so no exactly-once guarantee is claimed.

## Credentials

| Family | Header | Endpoints |
|---|---|---|
| Maps | `X-API-Key` | places, geocode, directions, distance matrix, validate-address, style, tiles |
| Tracking | `Authorization: Bearer` | `/v1/tracking`, `/v1/webhooks` |

Neither belongs in a shipped app. Device ingest uses a short-lived ingest
credential minted by your backend:

```swift
// Backend, with the organization tracking key:
let credential = try await client.issueIngestToken(sessionId)

// Device, with only that credential:
let ingest = client.ingest(credential: credential.token, organizationId: organizationId)
try await ingest.sendLocation(sessionId, event: event)
```

## Realtime

```swift
for try await frame in try client.streamSession(sessionId) {
    if frame.type == "location" {
        print(frame.id ?? "", frame.data)
    }
}
```

The stream opens when iteration starts and closes when the consuming task is
cancelled. The platform does not support `Last-Event-ID` resume: reconnect and
re-read the snapshot.

## Webhooks

```swift
let genuine = BardiyaClient.verifyWebhookSignature(
    secret: secret,
    timestamp: timestamp,
    body: rawBody,          // Data, exactly as received
    signature: signatureHeader
)
```

The scheme is `v1=hex(HMAC-SHA256(secret, "<timestamp>." + body))` with a
300-second replay window. Always verify the **raw** body: re-encoding the JSON
changes the digest.

## iOS: location

```swift
import BardiyaMapLocation

let tracker = BardiyaLocationTracker()
tracker.requestAuthorization()          // only after a user action

switch tracker.start { location in
    print(location.coordinate)
} {
case .started: break
case .permissionRequired: break
case .providerUnavailable: break
}
```

`start` never prompts, never runs without authorization and never survives
`stop`. Background location is **not** provided: it needs the `location`
background mode and a deliberate product decision.

## iOS: MapLibre

The style URL must be served by **your backend**, which authorizes the request
and returns the Bardiya style with its tile, glyph and sprite URLs rewritten. A
Bardiya Maps key inside an app bundle is readable, so the helper accepts a URL
only.

```swift
import BardiyaMapUI

let controller = BardiyaMapController(mapView: mapView)
// Your backend proxy, never https://api.bardiyamap.com/v1/style.json?api_key=...
controller.loadStyle(styleURL: URL(string: "https://your-backend.example/bardiya/style.json")!)

// In mapView(_:didFinishLoading:):
controller.moveCamera(latitude: 30.0444, longitude: 31.2357, zoom: 12)
controller.addMarker(latitude: 30.0444, longitude: 31.2357, title: "Cairo")

let response = try await client.directions(request)
controller.showRoute(BardiyaMaps.routeCoordinates(response.routes[0]))
```

GeoJSON `[longitude, latitude]` order is handled in one place.

## Building

```bash
swift build            # core package; Linux or macOS
swift test             # core package; Linux or macOS
python sdk/swift/generate.py   # drift gate for generated sources
```

The iOS packages are separate:

```bash
cd sdk/swift/BardiyaMapUI
swift build            # requires Xcode
```

That command alone does not qualify iOS: conditional `canImport` guards can
exclude the native code on a host build. Use the sample's explicit installed
iOS Simulator destination recipe for the future native build/test gate.

## License

Apache-2.0. See `LICENSE` and `NOTICE`.
