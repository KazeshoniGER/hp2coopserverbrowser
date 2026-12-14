package main

import (
	"sort"
	"strings"
)

// In-game texts of the mod, in the launcher language. The launcher writes
// them into HP2Coop.ini; the mod only shows them. Placeholders: {name}
// (partner name), {n} (vote count), {map} (map name); the mod fills them
// in, names last, so a name can never add placeholders.
// The game reads INI files as Windows-1252: Polish is written without its
// special letters, they would show as "?".
var gameTextKeys = []string{
	"SkipVoteText", "SkipHintText",
	"MsgWaiting", "MsgConnected", "MsgLost", "MsgDisconnected",
	"MsgFollowing", "MsgLumos", "MsgPartnerHere", "MsgPortFailed", "MsgLeft",
	"DownSelfText", "DownPartnerText", "ReviveText", "MsgRevivedYou", "MsgYouRevived", "MsgBothDown",
	"DownSelfWaitText", "DownPartnerWaitText",
}

var gameTexts = map[string]map[string]string{
	"en": {
		"DownSelfWaitText": "You are unconscious - you get up at the next cutscene", "DownPartnerWaitText": "{name} is unconscious until the next cutscene",
		"DownSelfText": "You are unconscious - {name} can revive you with a spell", "DownPartnerText": "{name} is unconscious - aim your wand at {name} and hold the spell", "ReviveText": "Reviving {name}... {n}%", "MsgRevivedYou": "{name} revived you", "MsgYouRevived": "You revived {name}", "MsgBothDown": "Both unconscious - restarting the level",
		"MsgLeft":      "{name} left the game",
		"SkipVoteText": "{name} wants to skip the cutscene ({n}/2)", "SkipHintText": "press Skip to agree",
		"MsgWaiting": "Waiting for your partner...", "MsgConnected": "Connected with {name}",
		"MsgLost": "Connection to {name} lost", "MsgDisconnected": "Co-op disconnected",
		"MsgFollowing": "Following {name} to {map}", "MsgLumos": "{name} revealed a Lumos secret",
		"MsgPartnerHere": "{name} is here", "MsgPortFailed": "Co-op connection could not be opened",
	},
	"de": {
		"DownSelfWaitText": "Du bist bewusstlos - du stehst bei der nächsten Zwischensequenz wieder auf", "DownPartnerWaitText": "{name} ist bis zur nächsten Zwischensequenz bewusstlos",
		"DownSelfText": "Du bist bewusstlos - {name} kann dich mit einem Zauber wiederbeleben", "DownPartnerText": "{name} ist bewusstlos - ziel mit dem Zauberstab auf {name} und halte den Zauber", "ReviveText": "Belebe {name} wieder... {n}%", "MsgRevivedYou": "{name} hat dich wiederbelebt", "MsgYouRevived": "Du hast {name} wiederbelebt", "MsgBothDown": "Beide bewusstlos - der Level startet neu",
		"MsgLeft":      "{name} hat das Spiel verlassen",
		"SkipVoteText": "{name} möchte die Cutscene überspringen ({n}/2)", "SkipHintText": "zum Zustimmen Überspringen drücken",
		"MsgWaiting": "Warte auf deinen Mitspieler...", "MsgConnected": "Verbunden mit {name}",
		"MsgLost": "Verbindung zu {name} verloren", "MsgDisconnected": "Koop-Verbindung getrennt",
		"MsgFollowing": "Folge {name} nach {map}", "MsgLumos": "{name} hat ein Lumos-Geheimnis aufgedeckt",
		"MsgPartnerHere": "{name} ist da", "MsgPortFailed": "Koop-Verbindung konnte nicht geöffnet werden",
	},
	"fr": {
		"DownSelfWaitText": "Tu es inconscient - tu te relèves à la prochaine cinématique", "DownPartnerWaitText": "{name} est inconscient jusqu'à la prochaine cinématique",
		"DownSelfText": "Tu es inconscient - {name} peut te ranimer avec un sort", "DownPartnerText": "{name} est inconscient - vise {name} avec ta baguette et maintiens le sort", "ReviveText": "Réanimation de {name}... {n}%", "MsgRevivedYou": "{name} t'a ranimé", "MsgYouRevived": "Tu as ranimé {name}", "MsgBothDown": "Tous les deux inconscients - le niveau redémarre",
		"MsgLeft":      "{name} a quitté la partie",
		"SkipVoteText": "{name} veut passer la cinématique ({n}/2)", "SkipHintText": "appuie sur Passer pour accepter",
		"MsgWaiting": "En attente de ton partenaire...", "MsgConnected": "Connecté avec {name}",
		"MsgLost": "Connexion avec {name} perdue", "MsgDisconnected": "Coop déconnectée",
		"MsgFollowing": "Tu suis {name} vers {map}", "MsgLumos": "{name} a révélé un secret Lumos",
		"MsgPartnerHere": "{name} est là", "MsgPortFailed": "Impossible d'ouvrir la connexion coop",
	},
	"es": {
		"DownSelfWaitText": "Estás inconsciente - te levantas en la siguiente cinemática", "DownPartnerWaitText": "{name} está inconsciente hasta la siguiente cinemática",
		"DownSelfText": "Estás inconsciente - {name} puede reanimarte con un hechizo", "DownPartnerText": "{name} está inconsciente - apunta a {name} con la varita y mantén el hechizo", "ReviveText": "Reanimando a {name}... {n}%", "MsgRevivedYou": "{name} te ha reanimado", "MsgYouRevived": "Has reanimado a {name}", "MsgBothDown": "Ambos inconscientes - el nivel se reinicia",
		"MsgLeft":      "{name} ha salido de la partida",
		"SkipVoteText": "{name} quiere saltar la escena ({n}/2)", "SkipHintText": "pulsa Saltar para aceptar",
		"MsgWaiting": "Esperando a tu compañero...", "MsgConnected": "Conectado con {name}",
		"MsgLost": "Conexión con {name} perdida", "MsgDisconnected": "Cooperativo desconectado",
		"MsgFollowing": "Siguiendo a {name} a {map}", "MsgLumos": "{name} ha revelado un secreto Lumos",
		"MsgPartnerHere": "{name} está aquí", "MsgPortFailed": "No se pudo abrir la conexión cooperativa",
	},
	"it": {
		"DownSelfWaitText": "Sei svenuto - ti rialzi alla prossima scena", "DownPartnerWaitText": "{name} è svenuto fino alla prossima scena",
		"DownSelfText": "Sei svenuto - {name} può rianimarti con un incantesimo", "DownPartnerText": "{name} è svenuto - punta la bacchetta su {name} e tieni premuto l'incantesimo", "ReviveText": "Rianimo {name}... {n}%", "MsgRevivedYou": "{name} ti ha rianimato", "MsgYouRevived": "Hai rianimato {name}", "MsgBothDown": "Entrambi svenuti - il livello ricomincia",
		"MsgLeft":      "{name} ha lasciato la partita",
		"SkipVoteText": "{name} vuole saltare la scena ({n}/2)", "SkipHintText": "premi Salta per accettare",
		"MsgWaiting": "In attesa del tuo compagno...", "MsgConnected": "Connesso con {name}",
		"MsgLost": "Connessione con {name} persa", "MsgDisconnected": "Coop disconnessa",
		"MsgFollowing": "Segui {name} verso {map}", "MsgLumos": "{name} ha svelato un segreto Lumos",
		"MsgPartnerHere": "{name} è qui", "MsgPortFailed": "Impossibile aprire la connessione coop",
	},
	"pl": {
		"DownSelfWaitText": "Jestes nieprzytomny - wstaniesz przy nastepnej scence", "DownPartnerWaitText": "{name} jest nieprzytomny do nastepnej scenki",
		"DownSelfText": "Jestes nieprzytomny - {name} moze cie ocucic zakleciem", "DownPartnerText": "{name} jest nieprzytomny - wyceluj w {name} rozdzka i przytrzymaj zaklecie", "ReviveText": "Cucenie {name}... {n}%", "MsgRevivedYou": "{name} cie ocucil", "MsgYouRevived": "Ocuciles {name}", "MsgBothDown": "Obaj nieprzytomni - poziom zaczyna sie od nowa",
		"MsgLeft":      "{name} opuscil gre",
		"SkipVoteText": "{name} chce pominac scenke ({n}/2)", "SkipHintText": "nacisnij Pomin, aby sie zgodzic",
		"MsgWaiting": "Czekam na partnera...", "MsgConnected": "Polaczono z {name}",
		"MsgLost": "Utracono polaczenie z {name}", "MsgDisconnected": "Rozlaczono co-op",
		"MsgFollowing": "Podazasz za {name} do {map}", "MsgLumos": "{name} odkryl sekret Lumos",
		"MsgPartnerHere": "{name} jest tutaj", "MsgPortFailed": "Nie udalo sie otworzyc polaczenia co-op",
	},
	"pt": {
		"DownSelfWaitText": "Estás inconsciente - levantas-te na próxima cena", "DownPartnerWaitText": "{name} está inconsciente até à próxima cena",
		"DownSelfText": "Estás inconsciente - {name} pode reanimar-te com um feitiço", "DownPartnerText": "{name} está inconsciente - aponta a varinha para {name} e mantém o feitiço", "ReviveText": "A reanimar {name}... {n}%", "MsgRevivedYou": "{name} reanimou-te", "MsgYouRevived": "Reanimaste {name}", "MsgBothDown": "Ambos inconscientes - o nível recomeça",
		"MsgLeft":      "{name} saiu do jogo",
		"SkipVoteText": "{name} quer pular a cena ({n}/2)", "SkipHintText": "aperte Pular para concordar",
		"MsgWaiting": "Esperando seu parceiro...", "MsgConnected": "Conectado com {name}",
		"MsgLost": "Conexão com {name} perdida", "MsgDisconnected": "Coop desconectado",
		"MsgFollowing": "Seguindo {name} para {map}", "MsgLumos": "{name} revelou um segredo Lumos",
		"MsgPartnerHere": "{name} está aqui", "MsgPortFailed": "Não foi possível abrir a conexão coop",
	},
	"nl": {
		"DownSelfWaitText": "Je bent bewusteloos - je staat op bij de volgende tussenscène", "DownPartnerWaitText": "{name} is bewusteloos tot de volgende tussenscène",
		"DownSelfText": "Je bent bewusteloos - {name} kan je met een spreuk reanimeren", "DownPartnerText": "{name} is bewusteloos - richt je toverstok op {name} en houd de spreuk vast", "ReviveText": "{name} reanimeren... {n}%", "MsgRevivedYou": "{name} heeft je gereanimeerd", "MsgYouRevived": "Je hebt {name} gereanimeerd", "MsgBothDown": "Allebei bewusteloos - het level begint opnieuw",
		"MsgLeft":      "{name} heeft het spel verlaten",
		"SkipVoteText": "{name} wil de tussenscène overslaan ({n}/2)", "SkipHintText": "druk op Overslaan om akkoord te gaan",
		"MsgWaiting": "Wachten op je partner...", "MsgConnected": "Verbonden met {name}",
		"MsgLost": "Verbinding met {name} verbroken", "MsgDisconnected": "Co-op verbroken",
		"MsgFollowing": "Je volgt {name} naar {map}", "MsgLumos": "{name} heeft een Lumos-geheim onthuld",
		"MsgPartnerHere": "{name} is er", "MsgPortFailed": "Co-op-verbinding kon niet worden geopend",
	},
}

// gameTextIni returns the "Key=Value" lines for lang (English for missing
// languages or keys). Values are single-line by construction.
func gameTextIni(lang string) string {
	m := gameTexts[lang]
	var b strings.Builder
	keys := append([]string{}, gameTextKeys...)
	sort.Strings(keys)
	for _, k := range keys {
		v, ok := m[k]
		if !ok {
			v = gameTexts["en"][k]
		}
		b.WriteString(k + "=" + v + "\r\n")
	}
	return b.String()
}
