extends RefCounted
## Wave 5a sfx wiring tests, run from tests/run_tests.gd (same style as
## art_wiring_tests.gd).
##
## Covers the sfx-integrity invariant that scene wiring alone can't prove:
## every clip scenes/sfx.gd's play() can be asked for by name must have a
## matching .wav on disk under assets/sfx/. Checked two ways per clip, same
## reasoning as art_wiring_tests.gd: FileAccess.file_exists() (the raw
## source wav, independent of any import step) and ResourceLoader.exists()
## (the same runtime-load-time check SFX.play() actually uses), so a wav
## present on disk but missing its committed `.import` sidecar is caught
## too, not just a missing wav.
##
## Mutation drill (brief acceptance criterion 6): temporarily move aside any
## one wav's `.import` sidecar — the matching ResourceLoader.exists()
## assertion goes red while the FileAccess.file_exists() one stays green;
## restore it and both are green again.

const SFX_DIR := "res://assets/sfx/"

## The full roster scenes/sfx.gd's play() is called with across
## main_menu.gd/battle.gd/reward.gd/settlement.gd — see the brief's spec 1.
const SFX_NAMES: Array[String] = [
	"click",
	"card_play",
	"hit",
	"block",
	"san_loss",
	"victory",
	"defeat",
	"card_draw",
	"relic_gain",
]


func run(check: Callable) -> void:
	_test_all_sfx_clips_exist(check)


func _test_all_sfx_clips_exist(check: Callable) -> void:
	check.call(SFX_NAMES.size() == 9, "sfx wiring: roster covers all 9 clips (got %d)" % SFX_NAMES.size())
	for clip_name in SFX_NAMES:
		var path := SFX_DIR + clip_name + ".wav"
		check.call(FileAccess.file_exists(path), "sfx wiring: clip exists for '%s' (%s)" % [clip_name, path])
		check.call(ResourceLoader.exists(path), "sfx wiring: clip resolves via ResourceLoader for '%s' (%s)" % [clip_name, path])
