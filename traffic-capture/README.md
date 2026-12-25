# traffic-capture

EIO's default log deliberately never records header values, request bodies or full URLs, and successful requests log at DEBUG only — enough for fault diagnosis, not enough to reconstruct a real client's playback sequence. This patch adds an opt-in, administrator-only **traffic capture** so one real playback can be recorded verbatim and later replayed as the template for an automatic keepalive player. It was written for that research and kept minimal on purpose: two new files plus small, localised hooks.

What it does when an administrator starts a session (`POST /admin/api/capture/start`, or `EIO_TRAFFIC_CAPTURE=1` at boot):

- every non-admin client request and every outbound hop is appended as one JSON line to `data/captures/<YYYY-MM-DD>/capture-<session>.jsonl` (0600, dated directories), correlated by the existing trace id;
- records are **verbatim, credentials included** (login bodies, `api_key` query values, Authorization/token headers) — this is a self-hosted deployment and only the operator reads the file; the default log's no-credentials posture is unchanged;
- the single exception is real media payload data: responses served as video/audio/image/HLS segments are recorded as metadata only (`responseBodyOmitted:"media"` — status, content type, lengths, bytes, duration), never as content; JSON/text responses (HLS playlists included) are stored, capped at 2 MiB per body — a gzip-compressed JSON body (EIO's own `gzipResponse` inside the logging middleware, or an upstream hop whose request negotiated gzip) is decompressed before it is stored, so the file holds readable JSON and the cap applies to the stored plaintext;
- capture is best-effort: a write error ends the session, never the request; with capture off (the permanent default) the cost is one atomic load.

Touched upstream files: `middleware.go` (inbound snapshot + response tee), `outbound_trace.go` (hop snapshot + response tee), `routes.go` (5 admin routes), `server.go` (store wiring, env auto-start, close). New files: `traffic_capture.go`, `handlers_admin_capture.go`, `traffic_capture_test.go`.

Origin: developed against ArizeSky/Emby-In-One `main` (2026-12); regenerate per the root README when upstream drifts `middleware.go`/`outbound_trace.go`.
