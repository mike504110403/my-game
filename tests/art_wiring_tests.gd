extends RefCounted
## Wave 4b art wiring tests, run from tests/run_tests.gd (same style as
## content_fill_tests.gd: each test calls the shared `check` Callable).
##
## Covers the art-integrity invariant that scene wiring alone can't prove:
## every card/enemy id CardDB knows about must have a matching PNG on disk
## under assets/art/. Checked two ways per id: FileAccess.file_exists() (the
## raw source PNG, independent of any import step — same reasoning as
## CardDB.validate()'s translations/strings.csv check) and
## ResourceLoader.exists() (the same runtime-load-time check the actual
## scenes use in battle.gd/reward.gd) — so a PNG present on disk but missing
## its committed `.import` sidecar (which ResourceLoader.exists() requires
## under --headless — see tests/scene_smoke_tests.gd's top comment) is
## caught too, not just a missing PNG.
##
## Mutation drill (brief acceptance criterion 3): temporarily rename any one
## card or enemy PNG — the matching assertion below goes red; rename it back
## and the suite is green again. Temporarily move aside any one `.import`
## sidecar — the matching ResourceLoader.exists() assertion goes red while
## the FileAccess.file_exists() one stays green; restore it and both are
## green again.

const CARDS_DIR := "res://assets/art/cards/"
const ENEMIES_DIR := "res://assets/art/enemies/"
const BG_MENU_PATH := "res://assets/art/bg/menu.png"
const BG_BATTLE_PATH := "res://assets/art/bg/battle.png"


func run(check: Callable) -> void:
	_test_all_card_art_exists(check)
	_test_all_enemy_art_exists(check)
	_test_background_art_exists(check)


func _test_all_card_art_exists(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var cards: Array = db.all_cards()
	check.call(cards.size() > 0, "art wiring: card pool is non-empty to exercise (got %d)" % cards.size())
	for card in cards:
		var card_id := String(card.get("id", ""))
		var path := CARDS_DIR + card_id + ".png"
		check.call(FileAccess.file_exists(path), "art wiring: card art exists for '%s' (%s)" % [card_id, path])
		check.call(ResourceLoader.exists(path), "art wiring: card art resolves via ResourceLoader for '%s' (%s)" % [card_id, path])


func _test_all_enemy_art_exists(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var enemies: Array = db.all_enemies()
	check.call(enemies.size() > 0, "art wiring: enemy roster is non-empty to exercise (got %d)" % enemies.size())
	for enemy in enemies:
		var enemy_id := String(enemy.get("id", ""))
		var path := ENEMIES_DIR + enemy_id + ".png"
		check.call(FileAccess.file_exists(path), "art wiring: enemy art exists for '%s' (%s)" % [enemy_id, path])
		check.call(ResourceLoader.exists(path), "art wiring: enemy art resolves via ResourceLoader for '%s' (%s)" % [enemy_id, path])


func _test_background_art_exists(check: Callable) -> void:
	check.call(FileAccess.file_exists(BG_MENU_PATH), "art wiring: menu/settlement background exists (%s)" % BG_MENU_PATH)
	check.call(FileAccess.file_exists(BG_BATTLE_PATH), "art wiring: battle background exists (%s)" % BG_BATTLE_PATH)
	check.call(ResourceLoader.exists(BG_MENU_PATH), "art wiring: menu/settlement background is importable at runtime (%s)" % BG_MENU_PATH)
	check.call(ResourceLoader.exists(BG_BATTLE_PATH), "art wiring: battle background is importable at runtime (%s)" % BG_BATTLE_PATH)
