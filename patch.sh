#!/usr/bin/env bash
# Apply this deployment's Emby-In-One patches to an upstream checkout, then
# run the test gate.
#
# Run from inside the upstream checkout (CI checks this repo out and
# ArizeSky/Emby-In-One into upstream/, then runs `bash ../patch.sh` there).
# Each patch lives in its own directory here as diff.patch, with a README.md
# saying what it does and how to regenerate it when upstream drifts it:
#
#   traffic-capture/            opt-in verbatim traffic recording for
#                               keepalive research (administrator-only API;
#                               media payloads metadata-only)
#   keepalive/                  automatic keepalive playback on the
#                               per-upstream activity policy (randomized
#                               start, Hills-shaped session, resume cleanup)
#   hills-profile/              every playback path (strict web and ordinary
#                               players) presents the captured Hills
#                               PlaybackInfo and session-event shapes on
#                               resident Hills upstreams (depends on keepalive)
#   search-filter/              drop unrelated upstream rows from CJK item
#                               searches (one upstream returns whole-library
#                               pollution for some terms)
#
# The tests run here, not in the workflow step that follows: a patched tree
# that isn't upstream's is exactly the tree a regression hides in, and
# patch.sh gates the image build — a red here publishes nothing. The gate
# mirrors upstream's ci.yml: vet + gofmt, then the full ordinary
# regression. GOMAXPROCS=1/-p=1 mirror upstream too: the SQLite driver is
# cgo over a vendored amalgamation, and parallel compiles of it are what
# OOMs small runners (this deployment's dev box froze twice on exactly
# that). The backend race shards upstream runs stay upstream's problem;
# this tree changes no concurrency-sensitive playback path beyond a
# mutex-guarded recorder, and the entrypoint race job's packages
# (cmd/emby-in-one, public) are covered by the full suite here.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

export GOMAXPROCS=1
export GOFLAGS=-p=1

apply() {
  local patch=$1 drifted=$2
  if ! git apply --check "$SCRIPT_DIR/$patch"; then
    echo "::error::$patch does not apply — upstream $drifted drifted. Regenerate it (see ${patch%/diff.patch}/README.md) or drop it."
    exit 1
  fi
  git apply "$SCRIPT_DIR/$patch"
}

apply traffic-capture/diff.patch "middleware.go, outbound_trace.go, routes.go or server.go"
apply keepalive/diff.patch "server.go, public/admin-activity.js or public/admin.html"
apply hills-profile/diff.patch "playback_fanout.go, playback_session_events.go, playback_routes.go or session_userdata.go"
apply search-filter/diff.patch "media_items_scan.go or local_filter_candidates.go"

echo "::group::go vet"
go vet ./...
echo "::endgroup::"

# gofmt is a gate upstream, so it is one here: the patch must arrive clean.
echo "::group::gofmt"
unformatted="$(gofmt -l cmd internal)"
if [ -n "$unformatted" ]; then
  echo "These files are not gofmt-clean:" >&2
  echo "$unformatted" >&2
  exit 1
fi
echo "::endgroup::"

echo "::group::go test (full ordinary regression)"
go test -parallel 1 -timeout 15m ./...
echo "::endgroup::"
