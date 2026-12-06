# Live API evidence

Captured 2026-10-02 via successful HTTPS GETs. Raw payloads are unchanged. [Manifest](manifest.json) records URLs, filesystem capture times, and SHA-256 hashes. Timetable data is historical evidence, not current travel advice.

| Seed station | Verified stop ID | Search response |
|---|---|---|
| Allee der Kosmonauten/Poelchaustr. | `900170019` | [JSON](locations-kosmonauten.json) |
| S Springpfuhl | `900171003` | [JSON](locations-springpfuhl.json) |
| U Voltastr. | `900007103` | [JSON](locations-volta.json) |
| S+U Gesundbrunnen | `900007102` | [JSON](locations-gesundbrunnen.json) |

The [departure sample](departures-volta.json) has a `departures` array; the [arrival sample](arrivals-volta.json) has `arrivals`. Both have a numeric `realtimeDataUpdatedAt`. Entries include offset-bearing ISO timestamps, numeric delays, nullable platforms, and nested line objects. Arrival labels use `provenance`; the nested `origin` may be the immediately preceding stop rather than the service origin. Departure labels use `direction`.

These successful samples do not prove every cancellation, malformed-data, or outage shape. Add clearly marked synthetic edge fixtures during implementation. Station discovery covered all four seeds; live boards were sampled at Voltastr. only.

The [provider documentation](https://v6.vbb.transport.rest/api.html), checked on 2026-10-02, states unauthenticated access and 100 requests/minute with a burst of 200. No fallback provider was validated. HTTP cache headers were not captured, so the app must not depend on an assumed header policy.
