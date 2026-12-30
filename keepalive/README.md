# keepalive

Some upstreams delete accounts that do not watch enough within a window. EIO already records, per upstream, a viewing-retention policy (interval + minimum qualified watch seconds) — until now it only reminded a human. This patch makes an enabled policy execute: once a server's qualified reference enters its due window, EIO quietly plays one item on that upstream the way the captured Hills Windows session did, then hides it from Continue Watching and records the qualified watch. It builds on `traffic-capture/` (apply order in `patch.sh`).

Configuration is the existing per-upstream activity policy in the admin panel (upstream list → 保活设置), no new settings surface:

- **启用保活提醒/自动保活** on/off per upstream (the panel switch);
- **interval** (days or UTC months) is the keepalive frequency;
- **minWatchSeconds** is the minimum watch length; the actual watch adds a random 0–45s;
- a manual reference date shifts the cycle like the reminder always has;
- a server with no qualified watch and no manual reference runs its first keepalive within the first minute of being enabled (jittered), then enters the normal cycle; a successful run stamps the summary's last-activity/last-qualified times, which is what the panel's 最近活动/有效观看 columns display.

Anti-patterning, modelled on the captured session:

- the start instant is drawn once per cycle from the 24h before the due time (half the interval when shorter), never a fixed clock time; a server that is overdue or has no evidence yet draws within the first minute instead (the loop also ticks once at startup), and failed attempts retry 1–4 hours out (uniform random, unbounded);
- on (re)connect Hills fetches its own user record (`GET /Users/{id}` with the client identity in the query string) before browsing or playback, and keepalive sends the same request first; the `/System/Info/Public` polls visible in captures are the container healthcheck (Wget) against EIO itself — never Hills and never forwarded upstream — so they are not simulated;
- executions are serialised by a mutex: at most one upstream plays keepalive at a time, however the tick loop evolves;
- each run logs its scheduled instant, start, playing item and completion (or failure) at INFO, so `docker logs` shows the lifecycle instead of only the outcome;
- Progress heartbeats every ~11s ±20% with realtime-advancing `PositionTicks`, Hills' exact 21-field body and DeviceProfile (`SubtitleStreamIndex` is -1 when the chosen source has no subtitle streams, 0 when it does; `AudioStreamIndex` is the ordinal of the source's default audio stream — all as Hills selects in captures);
- the media fetch opens `Range: bytes=0-` before `Sessions/Playing` (its first packet is `IsPaused:true`, as Hills sends), reads at roughly the source bitrate; Hills' bounded first-16MiB probe (`Range: bytes=0-16777215`) precedes it, best-effort, as in 10 of 11 captured sessions; media requests take the outbound transport's identity `Accept-Encoding` (the exact-range policy every EIO media request follows, rather than the captured Hills encodings); a DirectStreamUrl outside the managed `/videos/` shape (e.g. HOHAI's `/smartstrm`) falls back to the standard stream address the proxy hop fetches instead;
- consecutive requests are spaced with random delays (library fetch → PlaybackInfo, PlaybackInfo → media, media → Playing, candidate retries, Stopped → HideFromResume) — never back-to-back;
- a PlaybackInfo answer's `DirectStreamUrl` is fetched byte-for-byte (path and raw query exactly as issued): tenant gateways like Lily sign the URL (`exp/ip/kid/session/sig/tenant`) and answer 403 to the generic outbound path's re-encoded, `api_key`-appended form, while the proxied byte-exact fetch succeeds; the PlaybackInfo request likewise mirrors Hills' identity query parameters and body `IsPlayback`/`UserId`, without which such gateways refuse hijack-served items with 410 "hijack playback required"; the outbound identity projection and wire style keep the `X-Emby-Language` query field for identities that carry no `X-Emby-Language` header (resident/custom), so the Hills language parameter survives to the wire;
- every request uses the upstream's configured resident/passthrough identity — with a resident Hills UA this is byte-for-byte the headers EIO already sends.

After `Stopped`, the item is hidden upstream (`POST /Users/{upstreamUser}/Items/{id}/HideFromResume?Hide=true`, the same call the admin-mode forward uses), so a keepalive play does not pollute Continue Watching. Direct upstream playback creates no local watch progress, so regular users' local resume lists are untouched either way.

Touched upstream files: `server.go` (loop lifecycle), `public/admin-activity.js` (disclaimer line), `public/admin.html` (switch label), `outbound_client_identity.go` and `outbound_style.go` (keep the `X-Emby-Language` query field the identity projection and wire style drop for identities without that header). New files: `keepalive.go`, `keepalive_test.go`.

Origin: sequence, bodies and cadence from a real Hills Windows 1.7.2 playback captured with `traffic-capture/` on 2026-12-12 (episode playback with pause/seek/track switches). Scheduler state is in-memory per cycle; a restart simply redraws the instant.
