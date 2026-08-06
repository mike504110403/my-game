class_name TranslationCheck
extends RefCounted
## TranslationCheck — shared translation-completeness check (P2b debt #4;
## originally P2a's meta-only MetaTranslationCheck, promoted here so
## EventDB and the meta loaders (MemoryTree, HeirloomVault) share one
## implementation instead of each hand-rolling the same dual-source check).
##
## For each key in the caller-supplied list, validates it two ways against
## translations/strings.csv (the source of truth for translations, not the
## compiled .translation resources):
##   1. present and non-empty for every locale in LOCALES, and the compiled
##      .translation resource matches the CSV value (a mismatch means
##      --import wasn't rerun after a CSV edit).
##   2. %s/%d format-specifier counts agree across locales (order-
##      insensitive — a translator may reorder placeholders to fit the
##      target language's grammar; only the count per specifier must
##      match). This half used to be EventDB-only (P1); folding it into the
##      shared check here closes that gap for MemoryTree's/HeirloomVault's
##      name_key/desc_key sets too (P2a never had it — those keys happen to
##      be un-parameterized today, but there's no schema rule stopping a
##      future one from carrying a %d, and this check should catch a
##      locale mismatch on it same as EventDB's keys do).
##
## Callers pass a flat Array of key strings (e.g. EventDB's event/choice/
## ending text_keys + its UI_TRANSLATION_KEYS, or MemoryTree's/
## HeirloomVault's name_key/desc_key sets) and an `errors` Array to append
## human-readable messages into — same shape every validate() in this
## codebase uses.

const STRINGS_CSV_PATH := "res://translations/strings.csv"
const LOCALES: Array[String] = ["en", "zh_TW"]


## Appends one error per (key, locale) that is missing/empty in
## strings.csv, one error per (key, locale) whose compiled .translation
## value doesn't match the CSV (stale, needs --import), and one error per
## key whose %s/%d specifier counts disagree across locales that do have a
## value.
##
## `csv_path` defaults to the real strings.csv and every production caller
## (EventDB, MemoryTree, HeirloomVault) relies on that default — it's
## overridable only so tests can exercise the CSV-vs-format-specifier
## pipeline against a throwaway fixture file instead of editing the real
## translations/strings.csv (same injectable-path idea as SaveStore's
## constructor).
static func validate_keys(keys: Array, errors: Array, csv_path: String = STRINGS_CSV_PATH) -> void:
	var csv_table := _load_csv_table(errors, csv_path)
	for key_v in keys:
		var key := String(key_v)
		if key == "":
			continue

		var locale_values: Dictionary = {}
		for locale in LOCALES:
			var found := false
			var csv_value := ""
			if csv_table.has(key) and (csv_table[key] as Dictionary).has(locale):
				csv_value = String((csv_table[key] as Dictionary)[locale])
				found = csv_value != "" and csv_value != key

			if not found:
				errors.append("translation: key '%s' missing or empty in strings.csv for locale '%s'" % [key, locale])
				continue

			locale_values[locale] = csv_value

			var compiled_value := _resolve_compiled_translation(key, locale)
			if compiled_value != csv_value:
				errors.append("translation: key '%s' locale '%s' — compiled .translation ('%s') is stale vs strings.csv ('%s'); rerun --import" % [key, locale, compiled_value, csv_value])

		_validate_format_specifiers(errors, key, locale_values)


## Compares %d/%s occurrence counts across every locale that has a value for
## `key` (locales missing a value were already flagged above and are simply
## skipped here). Order-insensitive on purpose — see the class header.
static func _validate_format_specifiers(errors: Array, key: String, locale_values: Dictionary) -> void:
	if locale_values.size() < 2:
		return
	var reference_locale: String = LOCALES[0]
	if not locale_values.has(reference_locale):
		return
	var reference_counts: Dictionary = _format_specifier_counts(String(locale_values[reference_locale]))
	for locale in locale_values.keys():
		if locale == reference_locale:
			continue
		var counts: Dictionary = _format_specifier_counts(String(locale_values[locale]))
		if counts != reference_counts:
			errors.append("translation: key '%s' format specifier mismatch between '%s' (%s) and '%s' (%s)" % [key, reference_locale, str(reference_counts), locale, str(counts)])


## Counts %s/%d occurrences in `text`. Static + pure so it can be unit-tested
## directly without going through the CSV/TranslationServer pipeline.
##
## "%%" (literal percent, per GDScript's/Python-style "%" string formatting)
## is consumed as a pair and never counted as — or allowed to feed into —
## a specifier: without this, "%%d" (a literal "%" followed by a literal
## "d", zero specifiers) would be misread as one %d specifier by naively
## pairing the second "%" with the trailing "d".
static func _format_specifier_counts(text: String) -> Dictionary:
	var counts := {"%s": 0, "%d": 0}
	var i := 0
	while i < text.length():
		if text[i] == "%" and i + 1 < text.length():
			var pair := text.substr(i, 2)
			if pair == "%%":
				i += 2
				continue
			if counts.has(pair):
				counts[pair] += 1
			i += 2
			continue
		i += 1
	return counts


static func _load_csv_table(errors: Array, csv_path: String = STRINGS_CSV_PATH) -> Dictionary:
	var table: Dictionary = {}

	if not FileAccess.file_exists(csv_path):
		errors.append("translations: %s not found" % csv_path)
		return table

	var f := FileAccess.open(csv_path, FileAccess.READ)
	if f == null:
		errors.append("translations: failed to open %s (error %d)" % [csv_path, FileAccess.get_open_error()])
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
