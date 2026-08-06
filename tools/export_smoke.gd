extends SceneTree
## Export-pack smoke test. NOT part of the default test suite — run_tests.gd
## never loads this, and it is not runnable against the source tree the way
## the rest of tests/** is. Run manually before every P5 upload:
##
##   godot --headless --path /path/to/sanity-toll --export-pack "Linux" /tmp/sanity_toll_smoke.pck
##   cd /tmp                                    # <- MUST NOT be inside the repo checkout, see below
##   godot --headless --main-pack /tmp/sanity_toll_smoke.pck -s res://tools/export_smoke.gd
##
## CRITICAL — the process's current working directory for the SECOND
## command must be outside the repo checkout (or the .pck copied to a
## neutral directory first, as above). Godot's res:// resolution for
## --main-pack runs can silently fall back to real files on disk found
## relative to the working directory when it also locates a project there,
## blending the actual source tree into res:// on top of the mounted pack
## — which defeats the entire point of this tool, since strings.csv
## legitimately exists on disk in the source tree (just not in the
## export), so a contaminated run reads it anyway and reports false
## success. This was caught during the P1 fix-round review's second pass:
## an earlier run of this exact check from inside the repo directory
## reported PASSED even with the pre-fix bug reinstated, because it was
## reading strings.csv off the source tree instead of the pack. The
## sanity sentinel below exists specifically so this can never happen
## silently again — it fails loudly instead of giving a false green.
##
## Why this tool exists at all: the P1 fix-round review caught a real
## shipped-build BLOCKER. EventDB.validate() used to read
## translations/strings.csv directly off disk to cross-check it against
## the compiled .translation resources — but strings.csv is an *import
## source* file (the same relationship a .png has to its .import sidecar)
## and is never included in an exported .pck, only its compiled
## .en/.zh_TW.translation outputs are. Running the old validate() against
## a real (uncontaminated) export produces 69 errors ("strings.csv not
## found" cascading into "key X missing" for every translation key), and
## main_menu.gd's start-gate (fix brief item T1) called that same
## validate() before letting the player start a run — which meant every
## exported build's "Start" button was permanently soft-locked. The fix
## split EventDB.validate() into validate_data() (schema + required-ids
## only, safe against an export) and validate_translations() (the CSV
## cross-check, dev-time only); main_menu.gd now gates on validate_data()
## specifically. This script proves that split holds against a REAL
## exported .pck — the source-tree test suite (tests/run_tests.gd) can't
## prove it, since it always runs against the uncompiled project where
## strings.csv is present on disk.
##
## P2b addendum: main_menu.gd's start gate grew from a single validate_data()
## call to three (EventDB + MemoryTree + HeirloomVault), after this exact
## BLOCKER class nearly recurred — the P2b brief originally claimed
## MemoryTree/HeirloomVault's validate() had "no CSV dependency" safe enough
## to gate on directly, which was wrong (both call through to
## TranslationCheck.validate_keys(), which reads strings.csv same as
## EventDB's old pre-fix validate() did). Caught before writing the gate,
## not after — see the P2b completion report — and fixed by giving
## MemoryTree/HeirloomVault the identical validate_data()/
## validate_translations() split EventDB already had. This script asserts
## all three modules' validate_data() against the real pack, not just
## EventDB's, for the same reason assertion 1 below exists at all.
##
## Asserts:
##   0. res://translations/strings.csv is NOT visible (the sanity sentinel
##      — if this fails, the whole run is void; see CRITICAL above).
##   1. EventDB.validate_data() is empty when run against the exported pack
##      (this is exactly what main_menu.gd's start-gate calls).
##   1b. MemoryTree.validate_data() is empty against the exported pack.
##   1c. HeirloomVault.validate_data() is empty against the exported pack.
##   2. res://translations/strings.en.translation still resolves from the
##      pack (confirms the compiled translation output did make it into
##      the export even though strings.csv itself didn't).
## Prints "EXPORT SMOKE PASSED" and exits 0 on success; otherwise prints
## the failures and exits 1.

func _initialize() -> void:
	# Untyped on purpose — see tests/run_tests.gd's _event_db field comment
	# for why a static type can't be inferred for an autoload singleton
	# fetched this way from a non-main-scene entry script.
	var event_db = root.get_node_or_null("EventDB")
	if event_db == null:
		print("EXPORT SMOKE FAILED: EventDB autoload not found — is this actually running against an exported pack via --main-pack?")
		quit(1)
		return

	# Sanity sentinel — must run before any other check, and its failure
	# must be unmistakably distinct from a real validate_data() failure.
	# See the CRITICAL header note above for exactly what this catches and
	# why: a pass on every other assertion below means nothing if this
	# would have failed.
	if FileAccess.file_exists("res://translations/strings.csv"):
		print("EXPORT SMOKE FAILED: environment unsound, not a data bug — res://translations/strings.csv is visible, which means this run is reading from the real source tree on disk instead of purely from the mounted .pck. Every other assertion in this script is meaningless under this contamination. Re-run with the process's working directory outside the repo checkout (see this file's header comment for the exact invocation).")
		quit(1)
		return

	var failures: Array[String] = []

	var data_errors: Array = event_db.validate_data()
	if not data_errors.is_empty():
		failures.append("EventDB.validate_data() returned %d error(s) against the exported pack: %s" % [data_errors.size(), str(data_errors)])

	# Untyped on purpose, same reason as event_db above — neither is an
	# autoload, but both are still fetched via load() from a non-main-scene
	# entry script, so a static type can't be inferred here either.
	var memory_tree_script = load("res://src/meta/memory_tree.gd")
	var memory_tree = memory_tree_script.new()
	var tree_errors: Array = memory_tree.validate_data()
	if not tree_errors.is_empty():
		failures.append("MemoryTree.validate_data() returned %d error(s) against the exported pack: %s" % [tree_errors.size(), str(tree_errors)])

	var heirloom_vault_script = load("res://src/meta/heirloom_vault.gd")
	var heirloom_vault = heirloom_vault_script.new()
	var vault_errors: Array = heirloom_vault.validate_data()
	if not vault_errors.is_empty():
		failures.append("HeirloomVault.validate_data() returned %d error(s) against the exported pack: %s" % [vault_errors.size(), str(vault_errors)])

	if not ResourceLoader.exists("res://translations/strings.en.translation"):
		failures.append("res://translations/strings.en.translation does not resolve from the exported pack")

	# Assert the shipped Start button directly, not by inference: instantiate
	# the real main menu from the pack and press Start. EventState.active is
	# assigned before change_scene_to_file(), so it stays observable even
	# though get_tree() is null on nodes under this -s harness.
	var menu_scene: PackedScene = load("res://scenes/main_menu.tscn")
	if menu_scene == null:
		failures.append("res://scenes/main_menu.tscn does not load from the exported pack")
	else:
		var event_state_script := load("res://src/events/event_state.gd")
		event_state_script.active = null
		var menu := menu_scene.instantiate()
		root.add_child(menu)
		menu.propagate_call("_ready")
		menu.call("_on_start_pressed")
		if event_state_script.active == null:
			failures.append("main_menu's Start button did not begin a run in the exported pack (its gate is likely calling the CSV-dependent validate() again)")
		root.remove_child(menu)
		menu.free()
		event_state_script.active = null

	if failures.is_empty():
		print("(the two get_tree()-null errors above, if present, are expected — pressing Start under this -s harness reaches change_scene_to_file() on a null tree after the assertion has already observed EventState.active)")
		print("EXPORT SMOKE PASSED")
		quit(0)
	else:
		print("--- EXPORT SMOKE FAILURES (%d) ---" % failures.size())
		for f in failures:
			print(" - %s" % f)
		print("EXPORT SMOKE FAILED")
		quit(1)
