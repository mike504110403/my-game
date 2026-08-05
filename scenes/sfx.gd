extends RefCounted
class_name SFX
## Shared sound-effect helper (Wave 5a ship prep). A `class_name` script is
## globally addressable (`SFX.play(...)`) without registering a new
## autoload — project.godot's autoload section stays untouched, matching
## this wave's brief (only icon config + audio import settings there).
##
## Fire-and-forget: each play() spawns a throwaway AudioStreamPlayer under
## the current scene tree's root, plays once, and frees itself on
## `finished` — callers never hold a reference or manage lifetime.
##
## Every clip lives at assets/sfx/<name>.wav (see tests/sfx_wiring_tests.gd
## for the full roster + integrity check). A missing clip logs push_error
## and is a no-op, same defensive pattern as the art-loading helpers in
## battle.gd/reward.gd — a missing sound must never crash or block play.

const SFX_DIR := "res://assets/sfx/"

## -6dB starting volume per the brief ("音量適中 -6dB 起調").
const VOLUME_DB := -6.0


static func play(sound_name: String) -> void:
	var main_loop := Engine.get_main_loop()
	if not (main_loop is SceneTree):
		return
	var tree := main_loop as SceneTree
	var path := SFX_DIR + sound_name + ".wav"
	if not ResourceLoader.exists(path):
		push_error("SFX clip missing: %s" % path)
		return

	var stream := load(path)
	if stream == null:
		push_error("SFX clip failed to load: %s" % path)
		return

	# Headless runs (tests, CI) have no audio device and quit before any
	# deferred call flushes — spawning players there only leaks at exit.
	if DisplayServer.get_name() == "headless":
		return

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = VOLUME_DB
	player.finished.connect(player.queue_free, CONNECT_ONE_SHOT)
	# Callers routinely play from _ready() (opening card_draw, relic_gain),
	# which runs while the root is still mid-add_child of the new scene and
	# blocked against structural changes — an immediate add_child() there
	# hard-fails with an engine error and the cue is lost (probed on
	# 4.7.1). Defer both calls: same-frame ordering keeps play() after the
	# node has entered the tree, and the one-frame delay is inaudible.
	tree.root.add_child.call_deferred(player)
	player.play.call_deferred()
