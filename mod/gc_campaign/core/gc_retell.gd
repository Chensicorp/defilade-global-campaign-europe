extends RefCounted
## The news that was written before the player changed the language. The log keeps finished sentences (saves too), so an old
## sentence is taken apart by the same dictionaries it was put together from: the phrase with its gaps, then what fills the gaps.
## Only a sentence understood to the last word is told again; any other stays as it was written, never half in each language.

const Tx := preload("gc_text.gd")
const Lang := preload("gc_lang.gd")
const State := preload("gc_battle_state.gd")
const Words := preload("gc_staff_words.gd")

## Sentences of the log that are written in the code in Russian and English, not in the dictionaries. tests/test_lang.gd holds them to the code.
const SAID := [
	["местные силы", "local forces"],
	["Город окружён, дороги к нему перерезаны: %s", "Surrounded, every road is cut: %s"],
	["Окружённый гарнизон сложил оружие: %s", "The surrounded garrison has laid down its arms: %s"],
	["%s: генерал %s повышен после успешных боёв", "%s: general %s has been promoted after successful battles"],
	["Выборы: правительство остаётся", "Elections: the government stays"],
	["Выборы: правительство уходит", "Elections: the government goes"],
	["накрыло колонну, %s: %s", "a column is hit, %s: %s"],
	["накрыло войска на постое в селе, %s: %s", "troops quartered in a village are hit, %s: %s"],
	["потери невелики", "light losses"], ["потери тяжёлые", "heavy losses"], ["от неё мало что осталось", "little is left of it"],
	[". Завод встал, недель простоя: %d", ". The factory stands still, weeks: %d"],
	[", подготовка наступления задержана", ", preparations for the offensive have been delayed"],
	["Противник ударил по району сосредоточения (%s), подготовка наступления задержана", "The enemy struck the staging area (%s), and preparations for the offensive have been delayed"],
	["%s переведена на другой фронт: %s", "The %s has been moved to another front: %s"],
	["%s осталась в порту: переправа невозможна", "The %s has stayed in port: the crossing is impossible"],
	["%s остановилась: дорога перерезана (%s)", "The %s has halted: the road to %s is cut"],
	["О крупной победе нашей армии сообщили газеты всех европейских столиц", "Newspapers in every European capital have reported our army's major victory"],
	["Европейские газеты сообщили о нашей победе", "European newspapers have reported our victory"],
	["Офицеры на фронте хвалят вас за выигранный бой", "Officers at the front praise you for the battle you won"],
	["Офицеры на фронте недовольны тем, как вы провели последний бой", "Officers at the front are unhappy with the way you led the last battle"],
	["Президент узнал, что доклад был ложным: %s остаётся у противника", "The president has learned that the report was false: the enemy still holds %s"],
	["Бой выигран. Вместе с подрядом на ремонт техники вы получили %s", "The battle is won. The contract for repairing equipment has brought you %s"],
	["Бой проигран. При списании потерянной техники вы получили %s", "The battle is lost. Writing off the lost equipment has brought you %s"],
	["Президент отказался подписать перемирие", "The president refused to sign the armistice"],
	["Счета арестованных генералов конфискованы, на эти деньги закуплены припасы для армии", "The accounts of the arrested generals have been confiscated, and the money has bought supplies for the army"],
	["Наши войска оставили регион: %s", "Our troops have left the region: %s"],
	["Наши войска заняли регион: %s", "Our troops have occupied the region: %s"],
	["%s: построено «%s»", "%s: %s, finished"], ["Окопы", "Trenches"], ["Окопы и проволока", "Trenches and wire"], ["Две линии окопов", "Two trench lines"],
	["Пулемётные гнёзда и мины", "Machine-gun nests and mines"], ["Бункеры", "Bunkers"],
	["В столице прошли беспорядки, на улицы вывели солдат", "There were riots in the capital, and soldiers were brought onto the streets"],
	["В столице прошли беспорядки. Президент требует от вас объяснений", "There were riots in the capital. The president demands an explanation from you"],
	["Проверка отдела закончена, нарушения устранены: %s", "The inspection of the department is complete, and the violations have been dealt with: %s"],
	["Генералы отправили в Кремль жалобу на ваши расследования", "The generals have sent the Kremlin a complaint about your investigations"],
	["Поезд с припасами не прибыл к месту назначения", "A supply train did not arrive at its destination"],
	["Их выбили с позиций", "The defenders are thrown back"], ["Атака отбита", "The attack is beaten off"],
	["Наши потери больше", "Our losses are heavier"], ["Потери противника больше", "The enemy's losses are heavier"], ["Потери сторон равны", "Losses are equal"],
]
const DEEP := 6                  # a sentence inside a sentence inside a sentence
const KEEP := 1500               # sentences remembered
const TRIES := 3000              # a sentence with no answer is given up, not turned over for ever

static var _cyr := RegEx.create_from_string("[А-Яа-яЁёІіЇїЄє]")
static var _uk := RegEx.create_from_string("[ІіЇїЄєҐґ’]")
static var _ru := RegEx.create_from_string("[ЫыЭэЁёЪъ]")
static var _gap := RegEx.create_from_string("%(\\+?d|s|%)|\\{[a-z_.]+\\}")
static var _number := RegEx.create_from_string("^[+\\-−]?\\d+$")
static var _army := RegEx.create_from_string("^(?:(\\d+)-(?:я армия|(?:ша|га|тя|та|ма|ва) армія)|(\\d+)(?:st|nd|rd|th) Army|(\\d+)\\.º Ejército)$")
static var _money := RegEx.create_from_string("^(?:\\$([\\d.]+) (bn|m)|([\\d,]+) (млрд|млн|mil M|M) ?\\$)$")
static var _es := RegEx.create_from_string("(?i)[áéíóúñ¿¡«]|\\b(el|la|los|las|de|del|en|un|una|al|y|por|para|con|se|su|que|ha|han)\\b")
static var _en := RegEx.create_from_string("(?i)\\b(the|of|in|at|on|an|and|to|by|for|with|is|are|has|have|its|from|against)\\b(?![áéíóúñ])")
static var _tables := {}         # language to tell in -> {"folder", "same": {text: text}, "forms": [[longest piece, RegEx, text with gaps]], "glue": [text]}
static var _tries := 0
static var _told := {}           # language | sentence -> the sentence in it

static func say(text: String, world) -> String:
	## A line of the log in the language of the interface.
	if text == "" or _tongue(text) == Tx.lang:
		return text
	var key := Tx.lang + "|" + text
	if not _told.has(key):
		if _told.size() > KEEP:
			_told = {}
		_tries = 0
		var x = _tell(text, _names(world), 0)
		_told[key] = x if x != null else text
	return _told[key]

static func _tongue(text: String) -> String:
	## The language a sentence was written in; "" when its words do not tell English from Spanish or its letters Russian from Ukrainian: then the dictionaries are asked.
	if _cyr.search(text) != null:
		return "uk" if _uk.search(text) != null else ("ru" if _ru.search(text) != null else "")
	var es := _es.search_all(text).size()
	var en := _en.search_all(text).size()
	return "" if es == en else ("es" if es > en else "en")

static func _names(world) -> Dictionary:
	## Countries, districts and generals: the world knows them in every language.
	var out := {}
	if world == null:
		return out
	for group in [world.factions, world.regions]:          # Algeria before Algiers: one word in Russian
		for id in group:
			var d: Dictionary = group[id]
			var ru := str(d.get("name_ru", "")) if d.get("name_ru") != null else ""
			var en := str(d.get("name_en", ""))
			_same(out, ru, en, func(l): return Lang.side(en, ru, l))
			var men = d.get("generals", [])
			var staff = d.get("staff", {})
			for g in (men.values() if men is Dictionary else men) + [d.get("leader")] + (staff.get("people", []) if staff is Dictionary else []):
				if g is Dictionary:
					_same(out, str(g.get("name_ru", "")), str(g.get("name", "")), func(l): return Lang.named(str(g.get("name", "")), l))
	return out

static func _same(out: Dictionary, ru: String, en: String, other: Callable) -> void:
	## One text in every language: from the others into the present one. other: language -> the text in it.
	var said := {"ru": ru, "en": en}
	for l in Tx.BOOKS:
		said[l] = str(other.call(l))
	var to: String = said[Tx.lang]
	if to in ["", "<null>"]:
		return
	for l in said:
		if l != Tx.lang and not said[l] in ["", "<null>"] and not out.has(said[l]):
			out[said[l]] = to

static func _pairs(x, out: Dictionary) -> void:
	## What happened to an operation: the file has Russian and English side by side.
	if x is Dictionary and x.get("ru") is String and x.get("en") is String:
		_same(out, x["ru"], x["en"], func(l): return Lang.told(x["ru"], "operation_incidents", l))
	elif x is Dictionary or x is Array:
		for y in (x.values() if x is Dictionary else x):
			_pairs(y, out)

static func _table() -> Dictionary:
	var t: Dictionary = _tables.get(Tx.lang, {})
	if not t.is_empty() and t["folder"] == Lang.folder:
		return t
	var same := {}
	for p in SAID + [["Мир", "World"]] + State.FELT.values().map(func(x): return [x[0], x[2]]) + State.FELT.values().map(func(x): return [x[1], x[3]]):
		_same(same, p[0], p[1], func(l): return Tx.by(p[1], l))
	for d in [Tx.RU, Tx.War.RU, Tx.Supply.RU, Tx.Politics.RU, Tx.Home.RU, Tx.Staff.RU]:
		for k in d:
			_same(same, str(d[k]), str(Tx.EN.get(k, k)), func(l): return Tx.by(k, l))
	var en := Lang.everything("en")
	for ru in en:
		_same(same, str(ru), str(en[ru]), func(l): return str(Lang.everything(l).get(ru, "")))
	_pairs(JSON.parse_string(FileAccess.get_file_as_string(Lang.folder.get_base_dir().path_join("operation_incidents.json"))), same)
	var forms := []
	var glue := []                   # " and hands it back to ", ", roads and rail cut"
	for s in same:
		var gaps := _gap.search_all(s)
		if gaps.is_empty():
			if s.length() > 3 and s[0] in " ,.":
				glue.append(s)
			continue
		var re := "(?s)^"
		var at := 0
		var piece := ""
		for i in gaps.size():
			var g: RegExMatch = gaps[i]
			var tied: bool = i + 1 < gaps.size() and gaps[i + 1].get_start() == g.get_end()      # "%s%s": the first takes the words
			var bit: String = str(s).substr(at, g.get_start() - at)
			piece = bit if bit.length() > piece.length() else piece
			re += _plain(bit) + ("%" if g.get_string() == "%%" else ("([+\\-−]?\\d+)" if g.get_string().ends_with("d") else ("(.+)" if tied else "(.*?)")))
			at = g.get_end()
		var tail := str(s).substr(at)
		piece = tail if tail.length() > piece.length() else piece
		if piece.strip_edges().length() >= 2:             # "%s: %s" says nothing by itself
			re += _plain(tail) + "$"
			forms.append([piece, re, same[s]])
			if gaps.size() > 1:                           # a name with a colon in it: the first gap may be the long one
				forms.append([piece, re.replace("(.*?)", "(.*)"), same[s]])
	forms.sort_custom(func(a, b): return a[0].length() > b[0].length() or (a[0].length() == b[0].length() and a[1] > b[1]))
	t = {"folder": Lang.folder, "same": same, "forms": forms, "glue": glue}
	_tables[Tx.lang] = t
	return t

static func _plain(s: String) -> String:
	var out := ""
	for c in s:
		out += "\\" + c if c in "\\^$.|?*+()[]{}/-" else c
	return out

static func _tell(s: String, names: Dictionary, deep: int):
	## The text in the other language, or null when some of it is unknown.
	if _number.search(s) != null or s.strip_edges() == "":
		return s
	var t := _table()
	for k in [s, s.left(1).to_upper() + s.substr(1)]:            # a name of a plan or a course stands in small letters inside a sentence
		var hit = names.get(k, t["same"].get(k))
		if hit != null:
			return str(hit) if k == s else str(hit).left(1).to_lower() + str(hit).substr(1)
	var army := _army.search(s)
	if army != null:
		var n := int(army.get_string(1) + army.get_string(2) + army.get_string(3))
		if Tx.lang == "es":
			return "%d.º Ejército" % n
		if Tx.lang == "uk":
			return Words.army_uk(n)
		return "%d-я армия" % n if Tx.lang == "ru" else "%d%s Army" % [n, "th" if n % 100 in [11, 12, 13] else {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]
	var sum := _money.search(s)
	if sum != null:                  # the way gc_staff.money() writes it
		var many := sum.get_string(2) + sum.get_string(4) in ["bn", "млрд", "mil M"]
		var x := (sum.get_string(1) + sum.get_string(3)).replace(",", ".").to_float()
		var out: String = Tx.t("$%.2f bn") % x if many else Tx.t("$%d m") % int(x)
		return out if Tx.lang == "en" else out.replace(".", ",")
	_tries += 1
	if deep >= DEEP or _tries > TRIES:
		return null
	for f in t["forms"]:
		if not (f[0] in s):
			continue
		if f[1] is String:
			f[1] = RegEx.create_from_string(f[1])
		var m: RegExMatch = f[1].search(s)
		if m == null:
			continue
		var parts := []
		for i in range(1, m.get_group_count() + 1):
			parts.append(_tell(m.get_string(i), names, deep + 1))
		if not (null in parts):
			var whole = _fill(str(f[2]), parts)
			if whole != null:
				return whole
	for k in t["glue"]:
		var from := s.find(k)
		if from > 0:
			var a = _tell(s.left(from), names, deep + 1)
			var b = _tell(s.substr(from + k.length()), names, deep + 1) if a != null else null
			if b != null:
				return str(a) + str(t["same"][k]) + str(b)
	for sep in [" — ", ": ", "; ", ". ", " (", ", "]:
		var at := s.find(sep)
		while at > 0:
			var a = _tell(s.left(at), names, deep + 1)
			var b = null
			if a != null:
				b = _tell(s.substr(at + sep.length()).trim_suffix(")"), names, deep + 1) if sep == " (" and s.ends_with(")") else (null if sep == " (" else _tell(s.substr(at + sep.length()), names, deep + 1))
			if b != null:
				return str(a) + sep + str(b) + (")" if sep == " (" else "")
			at = s.find(sep, at + sep.length())
	return null

static func _fill(form: String, parts: Array):
	var gaps := _gap.search_all(form)
	var out := ""
	var at := 0
	var i := 0
	for g in gaps:
		out += form.substr(at, g.get_start() - at)
		at = g.get_end()
		if g.get_string() == "%%":
			out += "%"
			continue
		if i >= parts.size():
			return null
		out += str(parts[i])
		i += 1
	return out + form.substr(at) if i == parts.size() else null
