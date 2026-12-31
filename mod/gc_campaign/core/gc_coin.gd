extends RefCounted
## In the game of its own (core/gc_power.gd) the one currency buys factories and pays for treaties as well as for shells,
## so there the same texts speak of money instead of supplies. The only place that knows both words; gc_text.gd asks it.

static var open := false         # set by the screen: the game on the table is played for money

## What an army carries with it stays supplies in every mode.
const KEEP := ["supplies: %s", "The army's supplies: %s before, %s now", "Supplies on the spot: %s. In reserve: men %d, supplies %d.", "But our troops are short of supplies.",
	"Without supplies the vehicles will not move and the artillery will have nothing to fire. The depots and roads must be checked before an attack."]

const WORDS := {
	"ru": [["Припасов на складах", "Средств в казне"], ["На складах припасов", "В казне средств"], ["на складах припасов", "в казне средств"], ["Не хватит припасов на складах", "Не хватит средств в казне"],
		["Со складов уйдёт", "Из казны уйдёт"], ["со складов", "из казны"], ["На склады вернулось", "В казну вернулось"], ["На складах %.0f", "В казне %.0f"], ["Когда склады опустеют", "Когда казна опустеет"],
		["припасами", "средствами"], ["припасах", "средствах"], ["припасам", "средствам"], ["припасов", "средств"], ["припасы", "средства"], ["Припасов", "Средств"], ["Припасы", "Средства"]],
	"uk": [["Припасів на складах", "Коштів у скарбниці"], ["На складах припасів", "У скарбниці коштів"], ["на складах припасів", "у скарбниці коштів"], ["На складах не вистачить", "У скарбниці не вистачить"],
		["Зі складів піде", "Зі скарбниці піде"], ["зі складів", "зі скарбниці"], ["На склади повернулося", "До скарбниці повернулося"], ["На складах %.0f", "У скарбниці %.0f"], ["Коли склади спорожніють", "Коли скарбниця спорожніє"],
		["припасами", "коштами"], ["припасах", "коштах"], ["припасам", "коштам"], ["припасів", "коштів"], ["припаси", "кошти"], ["Припасів", "Коштів"], ["Припаси", "Кошти"]],
	"es": [["en los depósitos", "en el tesoro"], ["En los depósitos", "En el tesoro"], ["de los depósitos", "del tesoro"], ["a los depósitos", "al tesoro"], ["Cuando los depósitos se vacíen", "Cuando el tesoro se vacíe"],
		["suministros", "fondos"], ["Suministros", "Fondos"]],
	"en": [["in the depots", "in the treasury"], ["In the depots", "In the treasury"], ["from the depots", "from the treasury"], ["to the depots", "to the treasury"], ["The depots are short of", "The treasury is short of"], ["Once the depots are empty", "Once the treasury is empty"],
		["supplies", "funds"], ["Supplies", "Funds"]],
}

static func say(text: String, en: String, lang: String) -> String:
	if en in KEEP:
		return text
	for x in WORDS.get(lang, []):
		text = text.replace(x[0], x[1])
	return text
