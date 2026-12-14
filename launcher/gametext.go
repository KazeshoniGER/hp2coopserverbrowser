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
}

var gameTexts = map[string]map[string]string{
	"en": {
		"MsgLeft":      "{name} left the game",
		"SkipVoteText": "{name} wants to skip the cutscene ({n}/2)", "SkipHintText": "press Skip to agree",
		"MsgWaiting": "Waiting for your partner...", "MsgConnected": "Connected with {name}",
		"MsgLost": "Connection to {name} lost", "MsgDisconnected": "Co-op disconnected",
		"MsgFollowing": "Following {name} to {map}", "MsgLumos": "{name} revealed a Lumos secret",
		"MsgPartnerHere": "{name} is here", "MsgPortFailed": "Co-op connection could not be opened",
	},
	"de": {
		"MsgLeft":      "{name} hat das Spiel verlassen",
		"SkipVoteText": "{name} möchte die Cutscene überspringen ({n}/2)", "SkipHintText": "zum Zustimmen Überspringen drücken",
		"MsgWaiting": "Warte auf deinen Mitspieler...", "MsgConnected": "Verbunden mit {name}",
		"MsgLost": "Verbindung zu {name} verloren", "MsgDisconnected": "Koop-Verbindung getrennt",
		"MsgFollowing": "Folge {name} nach {map}", "MsgLumos": "{name} hat ein Lumos-Geheimnis aufgedeckt",
		"MsgPartnerHere": "{name} ist da", "MsgPortFailed": "Koop-Verbindung konnte nicht geöffnet werden",
	},
	"fr": {
		"MsgLeft":      "{name} a quitté la partie",
		"SkipVoteText": "{name} veut passer la cinématique ({n}/2)", "SkipHintText": "appuie sur Passer pour accepter",
		"MsgWaiting": "En attente de ton partenaire...", "MsgConnected": "Connecté avec {name}",
		"MsgLost": "Connexion avec {name} perdue", "MsgDisconnected": "Coop déconnectée",
		"MsgFollowing": "Tu suis {name} vers {map}", "MsgLumos": "{name} a révélé un secret Lumos",
		"MsgPartnerHere": "{name} est là", "MsgPortFailed": "Impossible d'ouvrir la connexion coop",
	},
	"es": {
		"MsgLeft":      "{name} ha salido de la partida",
		"SkipVoteText": "{name} quiere saltar la escena ({n}/2)", "SkipHintText": "pulsa Saltar para aceptar",
		"MsgWaiting": "Esperando a tu compañero...", "MsgConnected": "Conectado con {name}",
		"MsgLost": "Conexión con {name} perdida", "MsgDisconnected": "Cooperativo desconectado",
		"MsgFollowing": "Siguiendo a {name} a {map}", "MsgLumos": "{name} ha revelado un secreto Lumos",
		"MsgPartnerHere": "{name} está aquí", "MsgPortFailed": "No se pudo abrir la conexión cooperativa",
	},
	"it": {
		"MsgLeft":      "{name} ha lasciato la partita",
		"SkipVoteText": "{name} vuole saltare la scena ({n}/2)", "SkipHintText": "premi Salta per accettare",
		"MsgWaiting": "In attesa del tuo compagno...", "MsgConnected": "Connesso con {name}",
		"MsgLost": "Connessione con {name} persa", "MsgDisconnected": "Coop disconnessa",
		"MsgFollowing": "Segui {name} verso {map}", "MsgLumos": "{name} ha svelato un segreto Lumos",
		"MsgPartnerHere": "{name} è qui", "MsgPortFailed": "Impossibile aprire la connessione coop",
	},
	"pl": {
		"MsgLeft":      "{name} opuscil gre",
		"SkipVoteText": "{name} chce pominac scenke ({n}/2)", "SkipHintText": "nacisnij Pomin, aby sie zgodzic",
		"MsgWaiting": "Czekam na partnera...", "MsgConnected": "Polaczono z {name}",
		"MsgLost": "Utracono polaczenie z {name}", "MsgDisconnected": "Rozlaczono co-op",
		"MsgFollowing": "Podazasz za {name} do {map}", "MsgLumos": "{name} odkryl sekret Lumos",
		"MsgPartnerHere": "{name} jest tutaj", "MsgPortFailed": "Nie udalo sie otworzyc polaczenia co-op",
	},
	"pt": {
		"MsgLeft":      "{name} saiu do jogo",
		"SkipVoteText": "{name} quer pular a cena ({n}/2)", "SkipHintText": "aperte Pular para concordar",
		"MsgWaiting": "Esperando seu parceiro...", "MsgConnected": "Conectado com {name}",
		"MsgLost": "Conexão com {name} perdida", "MsgDisconnected": "Coop desconectado",
		"MsgFollowing": "Seguindo {name} para {map}", "MsgLumos": "{name} revelou um segredo Lumos",
		"MsgPartnerHere": "{name} está aqui", "MsgPortFailed": "Não foi possível abrir a conexão coop",
	},
	"nl": {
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
