extends RefCounted
## The other languages of the texts in the data files (events, stories, cards, captions, names of movements).
## The files hold Russian; data/world2026/lang/en/<name of the file>.json holds {"the Russian text exactly as in the file": "the English one"}, lang/es the same in Spanish.
## Names (countries, districts, people, posts) have their Spanish in lang/es/names.json by the English name.
## State and saves keep the Russian text, it is translated when it is shown: the language switches with the interface.
## A text without a translation is shown as it is; tests/test_lang.gd does not let one through.

const Tx := preload("gc_text.gd")

const NAMES := "names"
static var folder := ""           # .../lang, set by gc_campaign.localise()
static var _read_from := ""
static var _files := {}           # language -> file name -> {Russian: translation}
static var _all := {}             # language -> every file together, the first one wins

static func _open() -> void:
	if _read_from == folder:
		return
	_read_from = folder
	_files = {}
	_all = {}

static func _book(lang: String) -> Dictionary:
	## The files of one language, read when it is first needed.
	_open()
	if not _files.has(lang):
		_files[lang] = {}
		_all[lang] = {}
		var dir := folder.path_join(lang)
		if folder != "" and DirAccess.dir_exists_absolute(dir):
			for f in DirAccess.get_files_at(dir):          # sorted by name
				if f.ends_with(".json"):
					var d = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(f)))
					if d is Dictionary:
						_files[lang][f.get_basename()] = d
						if f != NAMES + ".json":
							_all[lang].merge(d)
	return _files[lang]

static func told(ru: String, file := "", lang: String = Tx.lang) -> String:
	## `file`: whose words these are, for short phrases that several files have.
	if lang == "ru":
		return ru
	var own: Dictionary = _book(lang).get(file, {})
	return str(own.get(ru, _all[lang].get(ru, ru)))

static func english(ru: String, file := "") -> String:
	return told(ru, file, "en")

static func everything(lang := "en") -> Dictionary:
	## {the Russian text: the translation} of every file together.
	_book(lang)
	return _all[lang]

static func name(en: String) -> String:
	## A country, a district, a person, a post in the language of the interface, by the English name. Not for Russian: the data has it.
	return spanish(en) if Tx.lang == "es" else en

static func spanish(en: String) -> String:
	return str(_book("es").get(NAMES, {}).get(en, en))

static func side(en: String, ru: String) -> String:
	## The Spanish name of a country, a district or a movement.
	var known: Dictionary = _book("es").get(NAMES, {})
	if known.has(en):
		return known[en]
	for x in [[" separatists", "Separatistas (%s)"], [" rebels", "Rebeldes (%s)"]]:      # made by gc_ops.gd
		if en.ends_with(x[0]):
			var of_ := en.trim_suffix(x[0])
			return x[1] % known.get(of_, of_)
	var said := told(ru, "movements", "es")
	return en if said == ru else said

static func form(en: String, how: String) -> String:
	## A place, an officer or a unit of the repeated events with its preposition: the texts say {city.in}, {raion.from}, {unit.gen}.
	## A district is "el distrito de ...", a town has no article.
	var s := ""
	if en.ends_with(" District"):
		s = "el distrito de " + name(en.trim_prefix("the ").trim_suffix(" District"))
	elif en.ends_with(" area"):
		s = "la zona de " + name(en.trim_prefix("the ").trim_suffix(" area"))
	elif en.begins_with("the ") and en.ends_with(" Brigade"):
		s = "la %d.ª Brigada" % int(en)
	else:
		s = name(en)
	match how:
		"gen", "from":
			return ("de " + s).replace("de el ", "del ")
		"dat", "to":
			return ("a " + s).replace("a el ", "al ")
		"in":
			return "en " + s
		"by":
			return ("cerca de " + s).replace("de el ", "del ")
		"ins":
			return "con " + s
	return s

static func of(text, file := "") -> String:
	## A text of the data in the language of the interface.
	return told(str(text), file)

static func all(x, file := ""):
	## The same for everything inside a card, an event, an option. Returns a copy when it translates.
	if Tx.lang == "ru":
		return x
	if x is String:
		return told(x, file)
	if x is Array:
		return x.map(func(y): return all(y, file))
	if x is Dictionary:
		var out := {}
		for k in x:
			out[k] = all(x[k], file)
		return out
	return x

static func person(p) -> String:
	## A general, a leader, an official in the language of the interface ("" when the data has no name).
	if not (p is Dictionary):
		return ""
	var ru := str(p.get("name_ru", ""))
	var en := str(p.get("name", ""))
	return ru if Tx.lang == "ru" and ru not in ["", "<null>"] else ("" if en == "<null>" else name(en))

const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

static func month(m: int) -> String:
	return Tx.t(MONTHS[clampi(m, 1, 12) - 1])

static func date(d: Dictionary) -> String:
	## {month, year}: "March 2027", "marzo de 2027".
	if Tx.lang == "es":
		return "%s de %d" % [month(int(d["month"])).to_lower(), int(d["year"])]
	return "%s %d" % [month(int(d["month"])), int(d["year"])]

static func names(faction: Dictionary, ru: String, en := "") -> void:
	## A movement gets its names in both languages (older saves knew only the Russian one).
	faction["name_ru"] = ru
	faction["name_en"] = en if en != "" else english(ru, "movements")
	faction["name"] = ru if Tx.lang == "ru" else (side(faction["name_en"], ru) if Tx.lang == "es" else str(faction["name_en"]))
