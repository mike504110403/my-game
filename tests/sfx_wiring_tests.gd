extends RefCounted
## Wave 5a sfx wiring tests, run from tests/run_tests.gd (same style as
## art_wiring_tests.gd).
##
## Covers the sfx-integrity invariant that scene wiring alone can't prove:
## every clip scenes/sfx.gd's play() is actually called with must have a
## matching .wav on disk under assets/sfx/. The roster is scanned straight
## out of scenes/*.gd source rather than hand-maintained here — a
## hand-maintained list can drift from the code (add/remove a SFX.play()
## call-site and forget to update it) and would silently stop being a real
## guard. Checked two ways per clip, same reasoning as art_wiring_tests.gd:
## FileAccess.file_exists() (the raw source wav, independent of any import
## step) and ResourceLoader.exists() (the same runtime-load-time check
## SFX.play() actually uses), so a wav present on disk but missing its
## committed `.import` sidecar is caught too, not just a missing wav.
##
## Mutation drill (brief acceptance criterion 6): temporarily move aside any
## one wav's `.import` sidecar — the matching ResourceLoader.exists()
## assertion goes red while the FileAccess.file_exists() one stays green;
## restore it and both are green again. A second drill (fix brief item 13):
## temporarily add a `SFX.play("nonexistent")` line to any scenes/*.gd file —
## the scan picks it up as part of the roster and the exists-checks for it
## go red; remove the line and both are green again.

const SFX_DIR := "res://assets/sfx/"
const SCENES_DIR := "res://scenes/"


func run(check: Callable) -> void:
	_test_all_sfx_clips_exist(check)


func _test_all_sfx_clips_exist(check: Callable) -> void:
	var roster := _scan_sfx_roster()
	check.call(roster.size() > 0, "sfx wiring: scan found at least one SFX.play() call across scenes/*.gd (got %d distinct names)" % roster.size())
	for clip_name in roster:
		var path := SFX_DIR + clip_name + ".wav"
		check.call(FileAccess.file_exists(path), "sfx wiring: clip exists for '%s' (%s)" % [clip_name, path])
		check.call(ResourceLoader.exists(path), "sfx wiring: clip resolves via ResourceLoader for '%s' (%s)" % [clip_name, path])


## Scans every scenes/*.gd source file line-by-line for SFX.play(...)
## call-sites and returns the de-duplicated, sorted set of clip names
## actually referenced. Works line-based rather than matching the whole
## call in one regex so it also catches call-sites where the argument is an
## expression rather than a bare string literal — e.g. battle.gd's
## `SFX.play("victory" if ... else "defeat")` — by pulling every quoted
## string out of any line that mentions SFX.play(.
func _scan_sfx_roster() -> Array[String]:
	var names: Dictionary = {}
	var dir := DirAccess.open(SCENES_DIR)
	if dir == null:
		return []

	var quoted := RegEx.new()
	quoted.compile("\"([^\"]+)\"")

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if file_name.ends_with(".gd"):
			var source := FileAccess.get_file_as_string(SCENES_DIR + file_name)
			for line in source.split("\n"):
				if line.find("SFX.play(") == -1:
					continue
				for result in quoted.search_all(line):
					names[result.get_string(1)] = true
		file_name = dir.get_next()
	dir.list_dir_end()

	var roster: Array[String] = []
	for key in names.keys():
		roster.append(key)
	roster.sort()
	return roster
