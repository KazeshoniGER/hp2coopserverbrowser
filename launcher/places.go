package main

import "strings"

// What players read instead of a map's file name, in the launcher and in the
// game. Custom maps keep their own name.

var placeLangs = []string{"en", "de", "fr", "es", "it", "pl", "pt", "nl", "zh"}

// place names in the order of placeLangs, and the maps they stand for.
var places = []struct {
	Maps string
	Name [9]string
}{
	{"privetdr", [9]string{"Privet Drive", "Ligusterweg", "Privet Drive", "Privet Drive", "Privet Drive", "Privet Drive", "Rua dos Alfeneiros", "Ligusterlaan", "女贞路"}},
	{"flyingfordcutscene", [9]string{"Flying car", "Fliegendes Auto", "Voiture volante", "Coche volador", "Auto volante", "Latający samochód", "Carro voador", "Vliegende auto", "飞车"}},
	{"adv1willow", [9]string{"Whomping Willow", "Peitschende Weide", "Saule cogneur", "Sauce boxeador", "Platano Picchiatore", "Wierzba bijąca", "Salgueiro Lutador", "Beukwilg", "打人柳"}},
	{"entryhall_hub", [9]string{"Entrance hall", "Eingangshalle", "Hall d'entrée", "Vestíbulo", "Sala d'ingresso", "Sala wejściowa", "Saguão de entrada", "Hal", "门厅"}},
	{"grandstaircase_hub", [9]string{"Grand staircase", "Großes Treppenhaus", "Grand escalier", "Gran escalera", "Scalone", "Wielkie schody", "Grande escadaria", "Groot trappenhuis", "大楼梯"}},
	{"grounds_hub", [9]string{"Castle grounds", "Schlossgelände", "Parc du château", "Terrenos del castillo", "Parco del castello", "Błonia", "Terrenos do castelo", "Kasteelterrein", "城堡场地"}},
	{"grounds_night", [9]string{"Castle grounds at night", "Schlossgelände bei Nacht", "Parc du château, la nuit", "Terrenos del castillo de noche", "Parco del castello di notte", "Błonia nocą", "Terrenos do castelo à noite", "Kasteelterrein bij nacht", "夜晚的城堡场地"}},
	{"greathall_g greathall_s", [9]string{"Great Hall", "Große Halle", "Grande Salle", "Gran Comedor", "Sala Grande", "Wielka Sala", "Salão Principal", "Grote Zaal", "礼堂"}},
	{"library", [9]string{"Library", "Bibliothek", "Bibliothèque", "Biblioteca", "Biblioteca", "Biblioteka", "Biblioteca", "Bibliotheek", "图书馆"}},
	{"library_night", [9]string{"Library at night", "Bibliothek bei Nacht", "Bibliothèque, la nuit", "Biblioteca de noche", "Biblioteca di notte", "Biblioteka nocą", "Biblioteca à noite", "Bibliotheek bij nacht", "夜晚的图书馆"}},
	{"ch1rictusempra", [9]string{"Rictusempra challenge", "Prüfung: Rictusempra", "Épreuve : Rictusempra", "Desafío: Rictusempra", "Sfida: Rictusempra", "Wyzwanie: Rictusempra", "Desafio: Rictusempra", "Uitdaging: Rictusempra", "“咧嘴呼啦啦”挑战"}},
	{"ch2skurge", [9]string{"Skurge challenge", "Prüfung: Skurge", "Épreuve : Skurge", "Desafío: Skurge", "Sfida: Skurge", "Wyzwanie: Skurge", "Desafio: Skurge", "Uitdaging: Skurge", "Skurge 挑战"}},
	{"ch3diffindo", [9]string{"Diffindo challenge", "Prüfung: Diffindo", "Épreuve : Diffindo", "Desafío: Diffindo", "Sfida: Diffindo", "Wyzwanie: Diffindo", "Desafio: Diffindo", "Uitdaging: Diffindo", "“四分五裂”挑战"}},
	{"ch4spongify", [9]string{"Spongify challenge", "Prüfung: Spongify", "Épreuve : Spongify", "Desafío: Spongify", "Sfida: Spongify", "Wyzwanie: Spongify", "Desafio: Spongify", "Uitdaging: Spongify", "Spongify 挑战"}},
	{"ch6wizardcard", [9]string{"Wizard card challenge", "Prüfung: Zauberkarten", "Épreuve : cartes de sorciers", "Desafío: cromos de magos", "Sfida: figurine dei maghi", "Wyzwanie: karty czarodziejów", "Desafio: figurinhas de bruxos", "Uitdaging: tovenaarskaarten", "巫师卡挑战"}},
	{"ch7gryffindor", [9]string{"Gryffindor challenge", "Prüfung: Gryffindor", "Épreuve : Gryffondor", "Desafío: Gryffindor", "Sfida: Grifondoro", "Wyzwanie: Gryffindor", "Desafio: Grifinória", "Uitdaging: Griffoendor", "格兰芬多挑战"}},
	{"adv3dungeonquest", [9]string{"Dungeons", "Kerker", "Cachots", "Mazmorras", "Sotterranei", "Lochy", "Masmorras", "Kerkers", "地下教室"}},
	{"adv4greenhouse cr_adv4greenhouseold", [9]string{"Greenhouses", "Gewächshäuser", "Serres", "Invernaderos", "Serre", "Szklarnie", "Estufas", "Kassen", "温室"}},
	{"adv6goyle", [9]string{"In search of Goyle", "Auf der Suche nach Goyle", "À la recherche de Goyle", "En busca de Goyle", "In cerca di Goyle", "W poszukiwaniu Goyle'a", "Em busca de Goyle", "Op zoek naar Goyle", "寻找高尔"}},
	{"adv7slythcomroom", [9]string{"Slytherin common room", "Gemeinschaftsraum der Slytherins", "Salle commune de Serpentard", "Sala común de Slytherin", "Sala comune di Serpeverde", "Pokój wspólny Slytherinu", "Sala comunal da Sonserina", "Leerlingenkamer van Zwadderich", "斯莱特林公共休息室"}},
	{"adv8forest", [9]string{"Forbidden Forest", "Verbotener Wald", "Forêt interdite", "Bosque prohibido", "Foresta Proibita", "Zakazany Las", "Floresta Proibida", "Verboden Bos", "禁林"}},
	{"adv9aragog", [9]string{"Aragog's lair", "Aragogs Höhle", "Repaire d'Aragog", "Guarida de Aragog", "Tana di Aragog", "Leże Aragoga", "Toca de Aragogue", "Hol van Aragog", "阿拉戈克的巢穴"}},
	{"adv10hermione_extended cr_adv10hermione", [9]string{"Hermione's search", "Hermines Suche", "La recherche d'Hermione", "La búsqueda de Hermione", "La ricerca di Hermione", "Poszukiwania Hermiony", "A busca de Hermione", "De zoektocht van Hermelien", "赫敏的探索"}},
	{"adv11acorridor", [9]string{"Corridor to the Chamber", "Gang zur Kammer", "Couloir vers la Chambre", "Pasillo hacia la Cámara", "Corridoio verso la Camera", "Korytarz do Komnaty", "Corredor para a Câmara", "Gang naar de Kamer", "通往密室的走廊"}},
	{"adv11bsecrets", [9]string{"Way into the Chamber", "Weg in die Kammer", "Chemin vers la Chambre", "Camino a la Cámara", "Via per la Camera", "Droga do Komnaty", "Caminho para a Câmara", "Weg naar de Kamer", "进入密室之路"}},
	{"adv12chamber", [9]string{"Chamber of Secrets", "Kammer des Schreckens", "Chambre des Secrets", "Cámara Secreta", "Camera dei Segreti", "Komnata Tajemnic", "Câmara Secreta", "Geheime Kamer", "密室"}},
	{"arena", [9]string{"Duelling arena", "Duellarena", "Arène de duel", "Arena de duelo", "Arena dei duelli", "Arena pojedynków", "Arena de duelos", "Duelleerarena", "决斗场"}},
	{"quidditch quidditch_intro quidditch_match", [9]string{"Quidditch stadium", "Quidditch-Stadion", "Stade de Quidditch", "Estadio de quidditch", "Stadio di Quidditch", "Stadion quidditcha", "Estádio de quadribol", "Zwerkbalstadion", "魁地奇球场"}},
	{"duel01 duel02 duel03 duel04 duel05 duel06 duel07 duel08 duel09 duel10", [9]string{"Duel", "Duell", "Duel", "Duelo", "Duello", "Pojedynek", "Duelo", "Duel", "决斗"}},
	{"beanrewardroom", [9]string{"Bean room", "Bohnenraum", "Salle des dragées", "Sala de grageas", "Stanza delle gelatine", "Pokój fasolek", "Sala dos feijõezinhos", "Bonenkamer", "豆子房间"}},
	{"sepia_hallway", [9]string{"Riddle's memory", "Riddles Erinnerung", "Souvenir de Jedusor", "El recuerdo de Riddle", "Il ricordo di Riddle", "Wspomnienie Riddle'a", "A lembrança de Riddle", "Herinnering van Riddle", "里德尔的记忆"}},
}

// placeNames: map file (lower case, no ending) -> what it is called in lang.
func placeNames(lang string) map[string]string {
	l := 0
	for i, k := range placeLangs {
		if k == lang {
			l = i
		}
	}
	m := map[string]string{}
	for _, p := range places {
		for _, f := range strings.Fields(p.Maps) {
			m[f] = p.Name[l]
		}
	}
	return m
}

// The game's fonts lack the Polish letters.
var plainPolish = strings.NewReplacer("ą", "a", "ć", "c", "ę", "e", "ł", "l", "ń", "n", "ó", "o", "ś", "s", "ź", "z", "ż", "z",
	"Ą", "A", "Ć", "C", "Ę", "E", "Ł", "L", "Ń", "N", "Ó", "O", "Ś", "S", "Ź", "Z", "Ż", "Z")

// The mod reads them as Map_<file> (CoopManager.MapText).
func init() {
	for _, p := range places {
		for _, f := range strings.Fields(p.Maps) {
			gameTextKeys = append(gameTextKeys, "Map_"+f)
		}
	}
	for lang, texts := range gameTexts {
		for f, name := range placeNames(lang) {
			if lang == "pl" {
				name = plainPolish.Replace(name)
			}
			texts["Map_"+f] = name
		}
	}
}
