class_name MetaTranslationCheck
extends RefCounted
## Shared translation-completeness check for the P2a meta modules
## (MemoryTree, HeirloomVault). Both loaders validate their own name_key/
## desc_key sets against translations/strings.csv using the same
## dual-source discipline as src/data/event_db.gd's _validate_translations
## (raw CSV vs. compiled TranslationServer resource — the CSV is the
## source of truth, so a stale compiled .translation after a CSV edit is
## also flagged, not just a missing key).
##
## Deliberately its own small file rather than reusing event_db.gd
## directly: the P2a brief requires the meta modules have zero dependency
## on the P1 event engine so they stay independently loadable/testable
## (see save_store.gd / memory_tree.gd / heirloom_vault.gd headers). This
## is shared only between the two meta loaders that both need it.

const STRINGS_CSV_PATH := "res://translations/strings.csv"
const LOCALES: Array[String] = ["en", "zh_TW"]


## Appends one error per (key, locale) that is missing/empty in
## strings.csv, and one error per (key, locale) whose compiled
## .translation value doesn't match the CSV (stale, needs --import).
static func validate_keys(keys: Array, errors: Array) -> void:
	var csv_table := _load_csv_table(errors)
	for key_v in keys:
		var key := String(key_v)
		if key == "":
			continue
		for locale in LOCALES:
			var found := false
			var csv_value := ""
			if csv_table.has(key) and (csv_table[key] as Dictionary).has(locale):
				csv_value = String((csv_table[key] as Dictionary)[locale])
				found = csv_value != "" and csv_value != key

			if not found:
				errors.append("translation: key '%s' missing or empty in strings.csv for locale '%s'" % [key, locale])
				continue

			var compiled_value := _resolve_compiled_translation(key, locale)
			if compiled_value != csv_value:
				errors.append("translation: key '%s' locale '%s' — compiled .translation ('%s') is stale vs strings.csv ('%s'); rerun --import" % [key, locale, compiled_value, csv_value])


static func _load_csv_table(errors: Array) -> Dictionary:
	var table: Dictionary = {}

	if not FileAccess.file_exists(STRINGS_CSV_PATH):
		errors.append("translations: %s not found" % STRINGS_CSV_PATH)
		return table

	var f := FileAccess.open(STRINGS_CSV_PATH, FileAccess.READ)
	if f == null:
		errors.append("translations: failed to open %s (error %d)" % [STRINGS_CSV_PATH, FileAccess.get_open_error()])
		return table

	var header: PackedStringArray = f.get_csv_line()
	var locale_columns: Dictionary = {}
	for i in range(header.size()):
		locale_columns[String(header[i])] = i

	for locale in LOCALES:
		if not locale_columns.has(locale):
			errors.append("translations: strings.csv missing '%s' column" % locale)

	while not f.eof_reached():
		var row: PackedStringArray = f.get_csv_line()
		if row.size() == 0:
			continue
		var key: String = String(row[0])
		if key == "":
			continue
		var row_data: Dictionary = {}
		for locale in LOCALES:
			if locale_columns.has(locale):
				var col: int = locale_columns[locale]
				if col < row.size():
					row_data[locale] = String(row[col])
		table[key] = row_data

	return table


static func _resolve_compiled_translation(key: String, locale: String) -> String:
	var translation := TranslationServer.get_translation_object(locale)
	if translation == null:
		return ""
	return String(translation.get_message(StringName(key)))
