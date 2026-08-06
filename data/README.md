# data/

JSON data files loaded by `EventDB` (`events.json`, `endings.json`), `MemoryTree`
(`skill_tree.json`), and `HeirloomVault` (`heirlooms.json`). JSON can't hold
comments, so notes that would otherwise live inline go here instead.

## events.json

- **P3 content**: the P1 placeholder 5-event chain (`ev_start`/`ev_alley`/
  `ev_ritual`/`ev_finale`, plus the fixed-id `ev_madness_onset`) has been
  fully replaced by the C-line "霧港" content — 25 events transcribed from
  `docs/story/c-line-script.md` (v1.1). `ev_finale` and its `grapple`/
  `accept` choices (the old priority-interleave test stub referenced by
  P2b's integration-debt item #7) no longer exist; `ev_madness_onset` kept
  its id (the engine hardcodes it as the forced SAN==0 transition target —
  see `src/events/event_state.gd`'s `MADNESS_ONSET_EVENT_ID`) but its
  content is entirely new P3 text.
- **`ev_mad_priest.take_empty_place`'s declared `"ending": "ending_death"`
  is a schema-satisfying placeholder, not the choice's real effective
  outcome.** Its actual effects are `hp:-999` — `EventState._resolve_transition()`
  checks `hp <= 0` before ever reading a choice's declared `goto`/`ending`
  (see that function's doc comment on forced-transition priority), and
  `-999` clamps `hp` to `0` against any plausible `max_hp` (even fully
  stacked with P2b meta bonuses, `max_hp` tops out around 110), so this
  choice *always* resolves via the forced-death path regardless of what it
  declares. The schema requires effects to declare exactly one of `goto`/
  `ending` though (`event_db.gd`'s `_validate_effects()`), so a value had to
  go there — `"ending_death"` was chosen because it's the value the forced
  path already produces, making the declaration inert rather than
  misleading. See `tests/reachability_tests.gd`'s `DEATH_WALKTHROUGH` for
  the mutation-tested proof that the forced path — not this declaration —
  is what actually fires.
