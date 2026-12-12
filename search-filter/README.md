# search-filter

An upstream that returns polluted search results can bury the real match. This patch filters CJK item searches locally to rows whose title fields actually contain the search term, before the per-upstream rows are merged and sorted.

## Investigation findings (2026-12-18/19)

Symptom: on the Android TV VidHub client, searching `遮天` returned a page starting with `119紧急呼叫`, `30岁的保健体育`, `99.9 刑事专业律师`, `Ado：`, `A频道`, sorted by SortName; the actual 《遮天》 series (present on Echo/Lily) was nowhere near the front. The same search in the Hills client worked.

From the 2026-12-18 capture (`capture-20261218T224522-e9e5cc.jsonl`) and read-only replays through the local EIO:

- The upstream `喵咪` (`gy.meowfly.de`, server_id `b5381796325d0afc`) answers CJK search queries with huge, mostly unrelated result sets. For `遮天` it returned 192,093 gzip bytes (Limit=5000, Fields=BasicSyncInfo...); the merged response was 946–962 Movie/Series rows, and 451 of the first 500 rows had neither `遮` nor `天` in their name. Every one of those unrelated rows maps to `喵咪` in `mappings.db` (as primary or additional instance).
- The pollution scales with the query and comes from `喵咪` alone. Same-day probes: `遮天` 946–962 rows; `狂飙` 627 rows (喵咪 847,253 gzip bytes); `三体` 4,162,430 bytes from 喵咪 (usually slower than the 3s search grace period, so the merged answer was clean 6 rows only when 喵咪 was excluded); `小城良方` returned the correct series plus one unrelated `神奇4侠：初露锋芒` (already visible in the 12-13 Hills capture); `斗破苍穹`, `凡人修仙传`, `现在就出发` returned small correct sets.
- ASCII and pinyin queries are normal and must not be filtered by title spelling: `Breaking Bad` returned 5 rows resolved through OriginalTitle, and `zhetian` returned 13 rows including pinyin matches (`只手遮天`, `王者天下`). The filter therefore activates only when SearchTerm contains a Han character.
- EIO's merge/sort is not at fault: the raw upstream response is already that large, and `sortCatalogItems` orders the merged set by the client's `SortBy=SortName` (Unicode order), which puts `遮`-titled rows near the end. `遮天` only looked "missing" because `喵咪`'s pollution dominated the page.

## What this patch does

- `searchTitleTerms` / `itemMatchesSearchTitle` / `filterSearchTitleItems` (`search_filter.go`): for a SearchTerm containing Han characters, split on whitespace and normalize each token (case-fold, drop whitespace/punctuation). Keep an item only when every token occurs in one of its title fields: `Name`, `OriginalTitle`, `SortName`, `ForcedSortName`, `FileName`, `SeriesName` (`Path` is excluded so a query naming a library folder cannot pass unrelated rows). ASCII-only queries (and queries with no Han character, e.g. pure kana) are returned untouched.
- `ensureSearchTitleFields` (`search_filter.go`): on those filtered queries, append `OriginalTitle` to the upstream `Fields` parameter if absent, so a match on the localized/original title is visible to the filter even when the client did not request that field.
- `media_items_scan.go` (`fetchMergedItemsFromUpstream`): call `ensureSearchTitleFields` on the prepared upstream query, and apply `filterSearchTitleItems` to the snapshot view *after* `catalogSnapshots.Fill`. Filtering after the fill keeps snapshot paging offsets and completeness measured on raw upstream rows while only real hits reach the merger (covers `/Users/{id}/Items`, `/Items`, container and hidden-library searches).
- `local_filter_candidates.go`: apply the same Fields addition and title filter on the ID-driven positive local-filter path (`SearchTerm` combined with `IsPlayed`/`IsFavorite` etc.).
- `search_filter_test.go`: token/normalization/fields/helper unit tests plus a fake-upstream integration test proving polluted rows are dropped for CJK queries, `OriginalTitle` is requested, repeated queries reuse the raw snapshot with identical filtering, and ASCII queries pass through unchanged.

Touched upstream files: `media_items_scan.go`, `local_filter_candidates.go`. New files: `search_filter.go`, `search_filter_test.go`. Applies after `hills-profile/` in `patch.sh`.

Limits: filtering covers CJK queries only, matching the observed pollution; ASCII/pinyin queries are deliberately left to upstream semantics. Items genuinely matched only through fields outside the title list (for example an overview-only hit) are dropped when a CJK query is filtered. The title list can be extended in `searchItemTitleFields` if a legitimate CJK match source needs it.

## Regenerating

The patch is based on upstream `ed34ef9` (and applies on newer upstream too) plus `traffic-capture/`, `keepalive/` and `hills-profile/` applied in order. Replay the patches in `patch.sh` order; on drift, `git apply --reject`, fix the `.rej`, commit the topic separately, then regenerate with `git diff <parent> <commit> > search-filter/diff.patch`.
