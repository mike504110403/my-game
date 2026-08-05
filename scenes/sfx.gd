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

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = VOLUME_DB
	tree.root.add_child(player)
	if not player.is_inside_tree():
		# A caller inside another node's _ready() can run while the tree is
		# mid-traversal and still blocked against structural changes (e.g.
		# battle.gd's opening-hand card_draw, reached via
		# scene_smoke_tests.gd's forced synchronous propagate_call) —
		# add_child() above only *queues* player's entry instead of
		# completing it, so calling play() now would error ("Playback can
		# only happen when a node is inside the scene tree"), and deferring
		# play() to run later would leak past a headless test run that
		# quits before its next idle frame. Drop this one cue silently:
		# skipping a sound beats crashing or leaking a resource at exit.
		player.queue_free()
		return
	player.finished.connect(player.queue_free, CONNECT_ONE_SHOT)
	player.play()
