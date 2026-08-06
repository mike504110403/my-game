# data/

JSON data files loaded by `EventDB` (`events.json`, `endings.json`), `MemoryTree`
(`skill_tree.json`), and `HeirloomVault` (`heirlooms.json`). JSON can't hold
comments, so notes that would otherwise live inline go here instead.

## events.json

- **`ev_finale.grapple` is a known P1/P3 test stub, not a real content
  choice.** It declares `"ending": "ending_calm"` and currently loses to
  `ev_finale.accept`, which fires first in file order whenever both would be
  reachable the same way — `grapple` is dominated by `accept` for any
  practical playthrough today. This is a known, accepted gap (P2b
  integration-debt item #7, `.claude/wip.md`), left alone deliberately: P3's
  full content pass replaces the whole placeholder event set anyway,
  including giving `grapple` its own distinct outcome (it's meant to be a
  costlier, SAN/HP-draining alternate path to the calm ending, per its
  effects — not a strict downgrade of `accept`). Do not "fix" this in
  isolation before P3; it exists as one of the reachability/regression test
  fixtures the P1 fix-round review built (`tests/reachability_tests.gd`,
  `tests/event_state_tests.gd`'s priority-interleave tests) and touching it
  without also updating those tests' expectations will break them.
