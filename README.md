# zydou/Emby-In-One

This repo holds only the patches this deployment applies to [ArizeSky/Emby-In-One](https://github.com/ArizeSky/Emby-In-One), the script that applies and tests them, and the CI that publishes the result as a container image. Upstream's code is a build input, checked out fresh every run.

## Layout

```text
patch.sh                     applies every patch, then runs vet + gofmt + the full suite
traffic-capture/             diff.patch + README.md
keepalive/                   diff.patch + README.md
web-profile/                 diff.patch + README.md
search-filter/               diff.patch + README.md
.github/workflows/daily.yml  daily build (below)
```

Each patch directory's README says what its patch does, which upstream files it touches, and where it came from. `patch.sh`'s header is the index.

## Daily build

`.github/workflows/daily.yml` (cron 08:00 UTC, plus manual dispatch):

1. The single job checks out ArizeSky/Emby-In-One at its latest `main` into `upstream/`.
2. Skip check: the job reads the labels of the already-published `ghcr.io/zydou/emby-in-one:latest` (`io.zydou.eio-upstream-sha`, `io.zydou.eio-deploy-sha`). It is skipped when the labels match main's SHA and this repo's SHA.
3. A changed tree runs `patch.sh` inside `upstream/`: apply the patches in order (`git apply --check` first — a drifted patch fails naming the upstream files it touched), then `go vet`, the gofmt gate, and the full test suite (`-parallel 1 -timeout 15m ./...`, mirroring upstream's ci.yml; `GOMAXPROCS=1`/`-p=1` so parallel SQLite amalgamation compiles cannot OOM the runner). A red publishes nothing.
4. It smoke-tests its image with upstream's own `scripts/docker-image-smoke.sh`.
5. It publishes `ghcr.io/zydou/emby-in-one:latest` (linux/amd64 only, from upstream's Dockerfile; image labels record upstream's SHA and this repo's SHA). No releases are published.

Upstream moves slowly — weeks can pass without a commit — hence the skip check in step 2: on an unchanged upstream (and unchanged patches) the daily run is a no-op that only compares SHAs. A new upstream commit or a changed patch here rebuilds `:latest`. Pushes to this repo do not trigger builds by themselves (cron + manual dispatch only); dispatch the workflow by hand after changing a patch.

## Updating a patch after upstream drift

When a run fails with "`<topic>/diff.patch` does not apply":

1. In a scratch Emby-In-One checkout at latest upstream, replay the patches in `patch.sh`'s order by hand. On the drifted one, `git apply --reject`, fix the `.rej` files by hand, delete the `.rej`s, and continue with the next patch.
2. Make one scratch commit per topic as you go. Then regenerate each changed topic's diff against its parent commit: `git diff <parent> <commit> > <topic>/diff.patch` (in this repo).
3. In a fresh upstream checkout, re-run `bash ../patch.sh` end to end and confirm it applies cleanly and the suite passes. Only then commit the new `diff.patch` here.
