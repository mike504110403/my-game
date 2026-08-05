extends RefCounted
## Unit tests for src/data/translation_check.gd (TranslationCheck), run from
## tests/run_tests.gd.
##
## P2b debt #4: this module used to be src/meta/translation_check.gd
## (MetaTranslationCheck), used only by MemoryTree/HeirloomVault and missing
## the %s/%d format-specifier agreement check EventDB's translation
## validation already had. It's now the single shared implementation
## (class_name TranslationCheck, aligned with its src/data/translation_check.gd
## filename) that EventDB, MemoryTree, and HeirloomVault all call — so
## MemoryTree.validate()/HeirloomVault.validate() gain the format-specifier
## check "for free" as of this extraction, exercised here directly at the
## shared function rather than duplicated per caller (there's only one
## implementation now to test).
##
## validate_keys()'s `csv_path` parameter (default: the real strings.csv,
## overridable) exists specifically so this file can drive a format-
## specifier mismatch through a throwaway fixture CSV instead of editing
## the real translations/strings.csv — same injectable-path idea as
## SaveStore's constructor.

const TranslationCheck := preload("res://src/data/translation_check.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_test_class_name_matches_filename(check)
	_test_validate_keys_flags_meta_style_format_specifier_mismatch(check)
	_test_validate_keys_allows_meta_style_matching_specifiers(check)
	_test_validate_keys_real_data_has_no_format_specifier_errors(check)


func _make_csv_path() -> String:
	_path_counter += 1
	return "user://test_translation_check_%d_%d.csv" % [Time.get_ticks_usec(), _path_counter]


func _write_csv(path: String, rows: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_line("keys,en,zh_TW")
	for row in rows:
		f.store_csv_line(row)
	f.close()


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(path):
		dir.remove(path)


## Debt #4's "class_name 與檔名對齊" requirement: the shared module's
## class_name (TranslationCheck) must match its filename
## (translation_check.gd) rather than trailing the old meta-only name
## (MetaTranslationCheck) now that it's shared. Read the file's own source
## text rather than reflecting on the preloaded class — GDScript treats a
## class_name'd script's preload() result as the class symbol itself, not
## a Script resource Object.get_global_name() can be called on.
func _test_class_name_matches_filename(check: Callable) -> void:
	var f := FileAccess.open("res://src/data/translation_check.gd", FileAccess.READ)
	var first_line := f.get_line()
	f.close()
	check.call(first_line == "class_name TranslationCheck", "src/data/translation_check.gd declares 'class_name TranslationCheck', aligned with its filename (got '%s')" % first_line)


## ★ Proves the meta side gains the format-specifier check via the shared
## extraction: a fixture key styled like a meta name_key/desc_key (not an
## event text_key) with mismatched %d counts across en/zh_TW is flagged —
## this is exactly what P2a's MetaTranslationCheck never checked.
func _test_validate_keys_flags_meta_style_format_specifier_mismatch(check: Callable) -> void:
	var path := _make_csv_path()
	_write_csv(path, [
		["skill_tree.fixture_mismatch.desc", "%d apples", "顆蘋果%d%d"],
	])

	var errors: Array = []
	TranslationCheck.validate_keys(["skill_tree.fixture_mismatch.desc"], errors, path)

	var found := false
	for e in errors:
		if String(e).find("skill_tree.fixture_mismatch.desc") != -1 and String(e).find("format specifier mismatch") != -1:
			found = true
	check.call(found, "validate_keys() flags a meta-style key ('skill_tree.*.desc') whose %%d count disagrees between en (1) and zh_TW (2)")

	_cleanup(path)


func _test_validate_keys_allows_meta_style_matching_specifiers(check: Callable) -> void:
	var path := _make_csv_path()
	_write_csv(path, [
		["heirloom.fixture_match.desc", "%d apples, %s here", "這裡有%s，%d顆蘋果"],
	])

	var errors: Array = []
	TranslationCheck.validate_keys(["heirloom.fixture_match.desc"], errors, path)

	var found_mismatch := false
	for e in errors:
		if String(e).find("format specifier mismatch") != -1:
			found_mismatch = true
	check.call(not found_mismatch, "validate_keys() reports no format-specifier mismatch when en/zh_TW specifier counts agree, order notwithstanding (unrelated 'stale .translation' errors for this uncompiled fixture key are expected and ignored)")

	_cleanup(path)


## Same real-data smoke MemoryTree.validate()/HeirloomVault.validate() rely
## on (see meta_memory_tree_tests.gd / meta_heirloom_vault_tests.gd's own
## "validate() returns no errors against real data" tests) — this one
## isolates the format-specifier half specifically, against the real
## skill_tree.json/heirlooms.json name_key/desc_key sets via the real
## strings.csv (no injected path).
func _test_validate_keys_real_data_has_no_format_specifier_errors(check: Callable) -> void:
	const MemoryTree := preload("res://src/meta/memory_tree.gd")
	const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

	var tree := MemoryTree.new()
	var vault := HeirloomVault.new()
	var errors: Array = []
	errors.append_array(tree.validate())
	errors.append_array(vault.validate())

	var mismatches: Array = []
	for e in errors:
		if String(e).find("format specifier mismatch") != -1:
			mismatches.append(e)
	check.call(mismatches.is_empty(), "the real skill_tree.json/heirlooms.json name_key/desc_key content has no en/zh_TW format-specifier mismatches (got: %s)" % str(mismatches))
