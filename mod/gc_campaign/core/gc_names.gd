extends RefCounted
## Names of the soldiers by the country they fight for. Defilade gives every man of the western army a western name (AARON GRAHAM)
## and keeps it in units/service_record.gd "first" and "last"; in the campaign the player's army may be any country's.

const Tx := preload("gc_text.gd")
const Uk := preload("gc_names_uk.gd")

## people -> [first names, last names], every name "Russian/English".
const NAMES := {
	"rus": ["Алексей/Aleksei Дмитрий/Dmitri Иван/Ivan Сергей/Sergei Николай/Nikolai Павел/Pavel Андрей/Andrei Михаил/Mikhail Юрий/Yuri Олег/Oleg Артём/Artyom Денис/Denis Кирилл/Kirill Максим/Maksim Роман/Roman Виктор/Viktor Илья/Ilya Егор/Yegor Степан/Stepan Антон/Anton Вадим/Vadim Константин/Konstantin Руслан/Ruslan Тимур/Timur",
		"Смирнов/Smirnov Кузнецов/Kuznetsov Попов/Popov Васильев/Vasilyev Соколов/Sokolov Михайлов/Mikhailov Новиков/Novikov Фёдоров/Fyodorov Морозов/Morozov Волков/Volkov Лебедев/Lebedev Семёнов/Semyonov Егоров/Yegorov Козлов/Kozlov Степанов/Stepanov Орлов/Orlov Андреев/Andreyev Макаров/Makarov Никитин/Nikitin Захаров/Zakharov Зайцев/Zaitsev Борисов/Borisov Яковлев/Yakovlev Романов/Romanov Воробьёв/Vorobyov Фролов/Frolov Белов/Belov Тарасов/Tarasov Гусев/Gusev Киселёв/Kiselyov Ильин/Ilyin Поляков/Polyakov Сорокин/Sorokin Ковалёв/Kovalyov Галиев/Galiyev Дорошин/Doroshin Рябов/Ryabov Щукин/Shchukin Лаптев/Laptev Гордеев/Gordeyev"],
	"ukr": ["Александр/Oleksandr Андрей/Andrii Иван/Ivan Сергей/Serhii Микола/Mykola Павло/Pavlo Михайло/Mykhailo Юрий/Yurii Олег/Oleh Артем/Artem Денис/Denys Кирилл/Kyrylo Максим/Maksym Роман/Roman Виктор/Viktor Илья/Illia Тарас/Taras Степан/Stepan Богдан/Bohdan Остап/Ostap Назар/Nazar Василь/Vasyl Дмитро/Dmytro Ярослав/Yaroslav",
		"Мельник/Melnyk Шевченко/Shevchenko Коваленко/Kovalenko Бондаренко/Bondarenko Бойко/Boiko Ткаченко/Tkachenko Кравченко/Kravchenko Ковальчук/Kovalchuk Коваль/Koval Олейник/Oliinyk Шевчук/Shevchuk Полищук/Polishchuk Бондар/Bondar Ткачук/Tkachuk Марченко/Marchenko Лисенко/Lysenko Руденко/Rudenko Савченко/Savchenko Петренко/Petrenko Кравчук/Kravchuk Клименко/Klymenko Павленко/Pavlenko Савчук/Savchuk Кузьменко/Kuzmenko Гаврилюк/Havryliuk Мороз/Moroz Гриценко/Hrytsenko Романюк/Romaniuk Карпенко/Karpenko Яценко/Yatsenko Литвин/Lytvyn Сидоренко/Sydorenko Гончар/Honchar Данилюк/Danyliuk Чёрный/Chornyi Козак/Kozak Зинченко/Zinchenko Дяченко/Diachenko Левченко/Levchenko Жук/Zhuk"],
	"pol": ["Пётр/Piotr Томаш/Tomasz Марцин/Marcin Якуб/Jakub Михал/Michal Адам/Adam Павел/Pawel Матеуш/Mateusz Кшиштоф/Krzysztof Лукаш/Lukasz Кароль/Karol Войцех/Wojciech",
		"Новак/Nowak Ковальский/Kowalski Вишневский/Wisniewski Вуйцик/Wojcik Каминский/Kaminski Левандовский/Lewandowski Зелинский/Zielinski Шиманский/Szymanski Возняк/Wozniak Домбровский/Dabrowski Козловский/Kozlowski Мазур/Mazur Яблонский/Jablonski Краковский/Krakowski Врубель/Wrobel Стемпень/Stepien"],
	"deu": ["Лукас/Lukas Феликс/Felix Йонас/Jonas Пауль/Paul Маттиас/Matthias Штефан/Stefan Тобиас/Tobias Ян/Jan Андреас/Andreas Флориан/Florian Мориц/Moritz Мартин/Martin",
		"Мюллер/Mueller Шмидт/Schmidt Шнайдер/Schneider Фишер/Fischer Вебер/Weber Майер/Meyer Вагнер/Wagner Беккер/Becker Шульц/Schulz Хофман/Hoffmann Кох/Koch Рихтер/Richter Кляйн/Klein Вольф/Wolf Нойман/Neumann Кремер/Kraemer"],
	"eng": ["Джеймс/James Дэниел/Daniel Оуэн/Owen Коннор/Conor Натан/Nathan Саймон/Simon Адам/Adam Лиам/Liam Том/Tom Гарри/Harry Джек/Jack Сэмюэл/Samuel",
		"Морган/Morgan Уорд/Ward Флинн/Flynn Тёрнер/Turner Купер/Cooper Хьюз/Hughes Бейли/Bailey Мерфи/Murphy Росс/Ross Грэм/Graham Кларк/Clark Уокер/Walker Райт/Wright Кэмпбелл/Campbell Келли/Kelly Паркер/Parker"],
	"fra": ["Люк/Luc Юго/Hugo Антуан/Antoine Тома/Thomas Жюльен/Julien Николя/Nicolas Матьё/Mathieu Пьер/Pierre Луи/Louis Поль/Paul Реми/Remi Этьен/Etienne",
		"Мартен/Martin Бернар/Bernard Дюбуа/Dubois Лоран/Laurent Мишель/Michel Лефевр/Lefebvre Леруа/Leroy Моро/Moreau Фурнье/Fournier Жирар/Girard Мерсье/Mercier Дюпон/Dupont Ламбер/Lambert Фонтен/Fontaine Русо/Rousseau Перрен/Perrin"],
	"ita": ["Лука/Luca Марко/Marco Маттео/Matteo Андреа/Andrea Паоло/Paolo Давиде/Davide Симоне/Simone Стефано/Stefano Антонио/Antonio Пьетро/Pietro Фабио/Fabio Джованни/Giovanni",
		"Росси/Rossi Феррари/Ferrari Эспозито/Esposito Бьянки/Bianchi Романо/Romano Коломбо/Colombo Риччи/Ricci Марино/Marino Греко/Greco Бруно/Bruno Галло/Gallo Конти/Conti Манчини/Mancini Коста/Costa Ломбарди/Lombardi Моретти/Moretti"],
	"esp": ["Матео/Mateo Диего/Diego Мигель/Miguel Рафаэль/Rafael Хавьер/Javier Карлос/Carlos Альваро/Alvaro Пабло/Pablo Серхио/Sergio Хорхе/Jorge Луис/Luis Мануэль/Manuel",
		"Гарсия/Garcia Лопес/Lopez Перес/Perez Санчес/Sanchez Торрес/Torres Рамос/Ramos Молина/Molina Ортега/Ortega Наварро/Navarro Кастро/Castro Коста/Costa Феррер/Ferrer Видаль/Vidal Сантос/Santos Морено/Moreno Рубио/Rubio"],
	"nor": ["Эрик/Erik Ларс/Lars Магнус/Magnus Нильс/Nils Андерс/Anders Йохан/Johan Свен/Sven Оскар/Oscar Хенрик/Henrik Олаф/Olaf Густав/Gustav Кристиан/Kristian",
		"Хансен/Hansen Йохансен/Johansen Ольсен/Olsen Ларсен/Larsen Андерсен/Andersen Нильсен/Nielsen Берг/Berg Линдберг/Lindberg Карлссон/Karlsson Лунд/Lund Бакке/Bakke Хольм/Holm Нюстрём/Nystrom Экман/Ekman Даль/Dahl Сандберг/Sandberg"],
	"fin": ["Юхани/Juhani Микко/Mikko Антти/Antti Яакко/Jaakko Вилле/Ville Тимо/Timo Матти/Matti Лаури/Lauri Ээро/Eero Калле/Kalle Маркус/Markus Рейн/Rein",
		"Корхонен/Korhonen Виртанен/Virtanen Мякинен/Makinen Ниеминен/Nieminen Хейккинен/Heikkinen Коскинен/Koskinen Лайне/Laine Сааринен/Saarinen Тамм/Tamm Саар/Saar Мяги/Magi Лехтонен/Lehtonen Ранта/Ranta Салонен/Salonen Кукк/Kukk Сепп/Sepp"],
	"bal": ["Йонас/Jonas Томас/Tomas Мантас/Mantas Лукас/Lukas Дариус/Darius Андрис/Andris Янис/Janis Марис/Maris Эдгарс/Edgars Витаутас/Vytautas Миндаугас/Mindaugas Рихардс/Rihards",
		"Казлаускас/Kazlauskas Петраускас/Petrauskas Янкаускас/Jankauskas Стонкус/Stonkus Буткус/Butkus Балтрунас/Baltrunas Берзиньш/Berzins Калниньш/Kalnins Озолс/Ozols Янсонс/Jansons Круминьш/Krumins Лиепа/Liepa Жукаускас/Zukauskas Вилкас/Vilkas Зариньш/Zarins Балодис/Balodis"],
	"ces": ["Ян/Jan Петр/Petr Томаш/Tomas Якуб/Jakub Мартин/Martin Марек/Marek Лукаш/Lukas Йозеф/Jozef Михал/Michal Ондржей/Ondrej Карел/Karel Вацлав/Vaclav",
		"Новак/Novak Свобода/Svoboda Новотный/Novotny Дворжак/Dvorak Черный/Cerny Прохазка/Prochazka Кучера/Kucera Веселый/Vesely Горак/Horak Немец/Nemec Марек/Marek Гудец/Hudec Балаж/Balaz Блага/Blaha Шимек/Simek Полак/Polak"],
	"hun": ["Ласло/Laszlo Иштван/Istvan Янош/Janos Золтан/Zoltan Габор/Gabor Петер/Peter Аттила/Attila Балаж/Balazs Тамаш/Tamas Андраш/Andras Ференц/Ferenc Бенце/Bence",
		"Надь/Nagy Ковач/Kovacs Тот/Toth Сабо/Szabo Хорват/Horvath Варга/Varga Киш/Kiss Мольнар/Molnar Немет/Nemeth Фаркаш/Farkas Балог/Balogh Папп/Papp Лакатош/Lakatos Такач/Takacs Юхас/Juhasz Шимон/Simon"],
	"rou": ["Андрей/Andrei Михай/Mihai Ион/Ion Штефан/Stefan Александру/Alexandru Думитру/Dumitru Влад/Vlad Кристиан/Cristian Раду/Radu Николае/Nicolae Богдан/Bogdan Флорин/Florin",
		"Попеску/Popescu Ионеску/Ionescu Попа/Popa Раду/Radu Дину/Dinu Стан/Stan Стойка/Stoica Чобану/Ciobanu Русу/Rusu Мунтяну/Munteanu Лупу/Lupu Морару/Moraru Чебан/Ceban Матей/Matei Лазар/Lazar Унгуряну/Ungureanu"],
	"srb": ["Милан/Milan Никола/Nikola Марко/Marko Стефан/Stefan Иван/Ivan Лука/Luka Душан/Dusan Горан/Goran Драган/Dragan Петар/Petar Борис/Boris Филип/Filip",
		"Йованович/Jovanovic Петрович/Petrovic Николич/Nikolic Маркович/Markovic Илич/Ilic Павлович/Pavlovic Ковачевич/Kovacevic Бабич/Babic Марич/Maric Юрич/Juric Новак/Novak Савич/Savic Попович/Popovic Лукич/Lukic Перич/Peric Станкович/Stankovic"],
	"bgr": ["Георги/Georgi Димитар/Dimitar Иван/Ivan Петр/Petar Николай/Nikolay Стоян/Stoyan Христо/Hristo Васил/Vasil Тодор/Todor Красимир/Krasimir Борис/Boris Ангел/Angel",
		"Иванов/Ivanov Георгиев/Georgiev Димитров/Dimitrov Петров/Petrov Николов/Nikolov Христов/Hristov Стоянов/Stoyanov Тодоров/Todorov Ангелов/Angelov Василев/Vasilev Колев/Kolev Маринов/Marinov Атанасов/Atanasov Костов/Kostov Велев/Velev Янев/Yanev"],
	"grc": ["Йоргос/Giorgos Яннис/Yannis Костас/Kostas Димитрис/Dimitris Никос/Nikos Панайотис/Panagiotis Василис/Vasilis Христос/Christos Андреас/Andreas Михалис/Michalis Ставрос/Stavros Спирос/Spyros",
		"Пападопулос/Papadopoulos Димитриу/Dimitriou Николаидис/Nikolaidis Георгиу/Georgiou Караянис/Karagiannis Влахос/Vlachos Иоанну/Ioannou Христодулу/Christodoulou Пападакис/Papadakis Константину/Konstantinou Макрис/Makris Алексиу/Alexiou Паппас/Pappas Сидерис/Sideris Зервас/Zervas Мавридис/Mavridis"],
	"tur": ["Мехмет/Mehmet Мустафа/Mustafa Ахмет/Ahmet Али/Ali Эмре/Emre Мурат/Murat Бурак/Burak Хасан/Hasan Кемаль/Kemal Орхан/Orhan Юсуф/Yusuf Эльчин/Elchin",
		"Йылмаз/Yilmaz Кая/Kaya Демир/Demir Челик/Celik Шахин/Sahin Йылдыз/Yildiz Айдын/Aydin Арслан/Arslan Доган/Dogan Кылыч/Kilic Асланов/Aslanov Чичек/Cicek Коч/Koc Курт/Kurt Озкан/Ozkan Шимшек/Simsek"],
	"arm": ["Арам/Aram Давид/Davit Тигран/Tigran Гор/Gor Нарек/Narek Ашот/Ashot Карен/Karen Ваграм/Vahram Артур/Artur Сурен/Suren Армен/Armen Левон/Levon",
		"Саркисян/Sargsyan Григорян/Grigoryan Арутюнян/Harutyunyan Акопян/Hakobyan Петросян/Petrosyan Мкртчян/Mkrtchyan Карапетян/Karapetyan Варданян/Vardanyan Манукян/Manukyan Оганесян/Hovhannisyan Геворгян/Gevorgyan Даниелян/Danielyan Аветисян/Avetisyan Галстян/Galstyan Мартиросян/Martirosyan Погосян/Poghosyan"],
	"geo": ["Георгий/Giorgi Давид/Davit Ника/Nika Лука/Luka Леван/Levan Заза/Zaza Ираклий/Irakli Гела/Gela Тенгиз/Tengiz Сандро/Sandro Вахтанг/Vakhtang Мамука/Mamuka",
		"Беридзе/Beridze Гелашвили/Gelashvili Капанадзе/Kapanadze Маисурадзе/Maisuradze Ломидзе/Lomidze Киладзе/Kiladze Чхеидзе/Chkheidze Джапаридзе/Japaridze Квирикашвили/Kvirikashvili Абашидзе/Abashidze Гогоберидзе/Gogoberidze Циклаури/Tsiklauri Мчедлидзе/Mchedlidze Нозадзе/Nozadze Хуцишвили/Khutsishvili Бурдули/Burduli"],
	"alb": ["Арбен/Arben Агрон/Agron Илир/Ilir Беким/Bekim Дритан/Dritan Эдон/Edon Флорин/Florin Гентиан/Gentian Лулзим/Lulzim Альбан/Alban Бесник/Besnik Дардан/Dardan",
		"Ходжа/Hoxha Шеху/Shehu Краснити/Krasniqi Гаши/Gashi Бериша/Berisha Мета/Meta Дервиши/Dervishi Лека/Leka Морина/Morina Крюезиу/Kryeziu Прифти/Prifti Гьока/Gjoka Кола/Kola Хаса/Hasa Марку/Marku Зека/Zeka"],
	"isr": ["Йонатан/Yonatan Давид/David Эйтан/Eitan Ноам/Noam Ариэль/Ariel Омер/Omer Идан/Idan Амит/Amit Рон/Ron Гай/Guy Йосеф/Yosef Том/Tom",
		"Коэн/Cohen Леви/Levi Мизрахи/Mizrahi Перец/Peretz Битон/Biton Дахан/Dahan Авраам/Avraham Фридман/Friedman Малка/Malka Азулай/Azoulay Кац/Katz Йосеф/Yosef Амар/Amar Хадад/Hadad Габай/Gabay Шарон/Sharon"],
	"ara": ["Ахмед/Ahmed Мухаммед/Mohammed Омар/Omar Халид/Khalid Юсуф/Yusuf Хасан/Hassan Карим/Karim Самир/Samir Тарик/Tariq Ибрагим/Ibrahim Фарид/Farid Наср/Nasr",
		"Хаддад/Haddad Мансур/Mansour Салех/Saleh Насер/Nasser Хамди/Hamdi Рахман/Rahman Джаббар/Jabbar Фарук/Farouk Халиль/Khalil Аббас/Abbas Захран/Zahran Сулейман/Suleiman Хури/Khoury Аззам/Azzam Бакри/Bakri Шариф/Sharif"],
	"irn": ["Реза/Reza Али/Ali Хосейн/Hossein Мехди/Mehdi Амир/Amir Саид/Saeed Бехруз/Behrouz Дариуш/Dariush Камран/Kamran Навид/Navid Азад/Azad Сияваш/Siavash",
		"Ахмади/Ahmadi Мохаммади/Mohammadi Карими/Karimi Хосейни/Hosseini Рахими/Rahimi Мусави/Mousavi Джафари/Jafari Садеги/Sadeghi Рашиди/Rashidi Моради/Moradi Кохи/Kouhi Замани/Zamani Наджафи/Najafi Бахрами/Bahrami Ростами/Rostami Кавиани/Kaviani"]}

const PEOPLE := {"RUS": "rus", "BLR": "rus", "KAZ": "rus", "bashkir": "rus", "grey": "rus", "garrisons": "rus", "transnistria": "rus", "UKR": "ukr", "POL": "pol", "DEU": "deu", "AUT": "deu", "CHE": "deu", "LUX": "deu", "patrols": "deu",
	"GBR": "eng", "IRL": "eng", "MLT": "eng", "ulster": "eng", "FRA": "fra", "BEL": "fra", "committees": "fra", "ITA": "ita", "ESP": "esp", "PRT": "esp", "catalonia": "esp", "NLD": "deu",
	"NOR": "nor", "SWE": "nor", "DNK": "nor", "ISL": "nor", "FIN": "fin", "EST": "fin", "LTU": "bal", "LVA": "bal", "CZE": "ces", "SVK": "ces", "HUN": "hun", "ROU": "rou", "MDA": "rou",
	"SRB": "srb", "HRV": "srb", "BIH": "srb", "MNE": "srb", "SVN": "srb", "srpska": "srb", "BGR": "bgr", "MKD": "bgr", "GRC": "grc", "CYP": "grc", "TUR": "tur", "AZE": "tur", "ncyprus": "tur", "kurd_turkey": "tur",
	"ARM": "arm", "GEO": "geo", "abkhazia": "geo", "ALB": "alb", "XKX": "alb", "ISR": "isr", "IRN": "irn", "kurd_iran": "irn",
	"basque": "esp", "scotland": "eng", "corsica": "fra", "padania": "ita", "ibar": "srb"}

## Surnames of invented generals where the list above is shared with a neighbour.
const OFFICERS := {
	"NLD": "Де Врис/De Vries Янсен/Jansen Баккер/Bakker Виссер/Visser Смит/Smit Мейер/Meijer Мюлдер/Mulder Бос/Bos Петерс/Peters Хендрикс/Hendriks",
	"PRT": "Силва/Silva Сантуш/Santos Феррейра/Ferreira Перейра/Pereira Оливейра/Oliveira Родригеш/Rodrigues Мартинш/Martins Соуза/Sousa Гомеш/Gomes Рибейру/Ribeiro",
	"EST": "Тамм/Tamm Саар/Saar Сепп/Sepp Мяги/Magi Каск/Kask Кукк/Kukk Ребане/Rebane Ильвес/Ilves Пярн/Parn Кооп/Koop",
	"LVA": "Берзиньш/Berzins Калниньш/Kalnins Озолс/Ozols Янсонс/Jansons Круминьш/Krumins Зариньш/Zarins Балодис/Balodis Витолс/Vitols Эглитис/Eglitis Петерсонс/Petersons",
	"LTU": "Казлаускас/Kazlauskas Петраускас/Petrauskas Янкаускас/Jankauskas Стонкус/Stonkus Буткус/Butkus Жукаускас/Zukauskas Вилкас/Vilkas Урбонас/Urbonas Навицкас/Navickas Раманаускас/Ramanauskas",
	"HRV": "Хорват/Horvat Ковачевич/Kovacevic Бабич/Babic Марич/Maric Юрич/Juric Новак/Novak Вукович/Vukovic Кнежевич/Knezevic Матич/Matic Павич/Pavic",
	"SVN": "Новак/Novak Хорват/Horvat Краньц/Kranjc Зупанчич/Zupancic Поточник/Potocnik Майцен/Majcen Космач/Kosmac Видмар/Vidmar Голоб/Golob Турк/Turk",
	"DNK": "Нильсен/Nielsen Йенсен/Jensen Хансен/Hansen Педерсен/Pedersen Андерсен/Andersen Кристенсен/Christensen Ларсен/Larsen Сёренсен/Sorensen Расмуссен/Rasmussen Мадсен/Madsen",
	"SWE": "Андерссон/Andersson Юханссон/Johansson Карлссон/Karlsson Нильссон/Nilsson Эрикссон/Eriksson Линдберг/Lindberg Нюстрём/Nystrom Экман/Ekman Сандберг/Sandberg Бергстрём/Bergstrom"}

static func surnames(faction: String) -> Dictionary:
	## {surname: its Russian spelling}; {} for a side without a list of its own.
	var out := {}
	if not OFFICERS.has(faction) and not PEOPLE.has(faction):
		return out
	var all: String = OFFICERS[faction] if OFFICERS.has(faction) else NAMES[PEOPLE[faction]][1]
	for pair in RegEx.create_from_string("([^/]+)/(De \\S+|\\S+)\\s*").search_all(all):
		out[pair.get_string(2)] = pair.get_string(1)
	return out

## Kazakh rulers for a country whose soldiers have Russian names in the lists above: first names, surnames, the same in Ukrainian.
const KAZAKH := ["Ержан/Yerzhan Нурлан/Nurlan Арман/Arman Данияр/Daniyar Тимур/Timur Асхат/Askhat", "Ахметов/Akhmetov Омаров/Omarov Ибраев/Ibraev Касымов/Kasymov Нургалиев/Nurgaliev Байжанов/Baizhanov Серикбаев/Serikbaev",
	"Єржан Нурлан Арман Даніяр Тимур Асхат", "Ахметов Омаров Ібраєв Касимов Нургалієв Байжанов Серікбаєв"]

static func invent(faction: String, dice: RandomNumberGenerator, not_these := []) -> Dictionary:
	## A person who does not exist: {name, name_ru, name_uk}. not_these: surnames that are taken, by their English spelling.
	var p: String = PEOPLE.get(faction, "ara")
	var kaz := faction == "KAZ"
	var firsts: PackedStringArray = (KAZAKH[0] if kaz else NAMES[p][0]).split(" ")
	var i := dice.randi() % firsts.size()
	var last := {}
	if kaz or surnames(faction).is_empty():
		for x in (KAZAKH[1] if kaz else NAMES[p][1]).split(" "):
			last[x.get_slice("/", 1)] = x.get_slice("/", 0)
	else:
		last = surnames(faction)
	var free: Array = last.keys().filter(func(x): return not x in not_these)
	var en: String = free[dice.randi() % free.size()]
	var uk: String = KAZAKH[3].split(" ")[last.keys().find(en)] if kaz else ukrainian(en)
	return {"name": "%s %s" % [firsts[i].get_slice("/", 1), en], "name_ru": "%s %s" % [firsts[i].get_slice("/", 0), last[en]],
		"name_uk": "%s %s" % [(KAZAKH[2] if kaz else Uk.UK[p][0]).split(" ")[i], uk if uk != "" else en]}

static func of(faction: String, id: int) -> Array:
	## [first, last] in the capitals and the language of the campaign; the same man always gets the same name.
	var lists: Array = NAMES[PEOPLE.get(faction, "ara")]
	var out := []
	var dice := RandomNumberGenerator.new()
	dice.seed = hash("%s|%d" % [faction, id])
	for i in 2:
		var all: PackedStringArray = lists[i].split(" ")
		var n: int = dice.randi() % all.size()
		out.append((all[n].get_slice("/", 0 if Tx.lang == "ru" else 1) if Tx.lang != "uk" else Uk.UK[PEOPLE.get(faction, "ara")][i].split(" ")[n]).to_upper())
	return out

static var _uk := {}

static func ukrainian(en: String) -> String:
	## The surname of an invented general by its English spelling, "" when it is not of these lists.
	if _uk.is_empty():
		_uk = Uk.MORE.duplicate()
		for f in OFFICERS:
			var said: PackedStringArray = Uk.OFFICERS[f].split("|")
			var n := 0
			for x in surnames(f):
				if not _uk.has(x):
					_uk[x] = said[n]
				n += 1
		for p in NAMES:
			var all: PackedStringArray = NAMES[p][1].split(" ")
			for n in all.size():
				var x := all[n].get_slice("/", 1)
				if not _uk.has(x):
					_uk[x] = Uk.UK[p][1].split(" ")[n]
	return str(_uk.get(en, ""))
