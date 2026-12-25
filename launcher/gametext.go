package main

import (
	"errors"
	"fmt"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// In-game texts of the mod, in the launcher language. The launcher writes
// them as the mod's own localization file HP2Coop.<ext> ([CoopManager]
// section) into the sandbox's System folder, for the text language <ext>
// the game runs with, plus HP2Coop.int in English for the engine's INT
// fallback. The mod reads them with Localize(..., "HP2Coop") and only shows
// them. Placeholders: {name} (partner name), {n} (vote count), {map} (map
// name); the mod fills them in, names last, so a name can never add
// placeholders.
// Written as Windows-1252 (Polish without its special letters: the game's
// fonts lack them), Chinese as UTF-16 with a Windows font (nativeFont).
var gameTextKeys = []string{
	"SkipVoteText", "SkipHintText",
	"MsgWaiting", "MsgConnected", "MsgLost", "MsgDisconnected",
	"MsgFollowing", "MsgLumos", "MsgPartnerHere", "MsgPortFailed", "MsgLeft",
	"DownSelfText", "DownPartnerText", "ReviveText", "MsgRevivedYou", "MsgYouRevived", "MsgBothDown",
	"DownSelfWaitText", "DownPartnerWaitText", "ReviveReadyText",
	"UnstuckButtonText", "UnstuckTipText", "ToFriendTipText", "MsgUnstuckNone", "MsgUnstuckBlocked", "MsgPartnerUnstuck", "MsgPartnerToYou", "MsgFallenToPartner", "MsgLockedToPartner", "MsgUnstuckWait", "CooldownInfoText",
	"QuickButtonText", "QuickLoadText", "QuickTipText", "MsgQuickSaved", "MsgQuickBlocked",
	"LoadButtonText", "LoadTipText", "MsgLoadMine", "MsgLoadPartner", "MsgLoadEnded", "MsgLoadGo", "LoadForceTipText", "MsgLoadForced",
	"MatchMeText", "MatchPartnerText", "MatchChooseText", "MatchWaitText", "MatchPickedText", "MatchWatchDuelText", "MatchWatchQuidText", "MatchWatchFlyText", "MsgMatchYou", "MsgQuidLeft",
	"MsgVersion",
	"RejoinWaitText", "RejoinReconnectText", "AloneButtonText", "AloneTipText", "MsgPlayingAlone",
	"CutAloneText", "CutSeenText", "RejoinBackText", "FirstJoinText", "MsgRejoinReload",
	"PauseHintText",
	"MsgAskHost", "MsgGuestWants",
	"MsgUnstuckScene", "MsgUnstuckDown", "MsgUnstuckBoss", "CutBusyText", "AloneWatchTipText", "AloneLoadTipText", "AloneHintText",
}

// nativeFont: a Windows font for languages whose letters the game's own
// fonts lack. The mod draws with it (CoopExtHud.NativeFont); their text
// files are written as UTF-16.
var nativeFont = map[string]string{"zh": "Microsoft YaHei"}

var gameTexts = map[string]map[string]string{
	"en": {
		"MsgUnstuckScene":   "Not possible during a cutscene",
		"MsgUnstuckDown":    "Not possible while you are unconscious - 'Teleport to {name}' can still help",
		"MsgUnstuckBoss":    "Not possible during a boss fight",
		"CutBusyText":       "{name} is still busy - the cutscene starts by itself after that",
		"AloneLoadTipText":  "Loads the last save",
		"AloneWatchTipText": "Ends the co-op with {name} and loads the last save",
		"AloneHintText":     "(Play on alone: ESC menu)",
		"MsgAskHost":        "{name} decides now when to go to {map} - go there together", "MsgGuestWants": "{name} wants to go to {map} - go through the exit yourself to agree",
		"RejoinBackText": "{name} is back and rejoining - the game goes on in a moment",
		"PauseHintText":  "Pause for both ({n} s) - go on: Esc",
		"FirstJoinText":  "Waiting for {name} - the game starts as soon as {name} has joined",
		"CutAloneText":   "Only you are watching this cutscene - Skip works right away, without a vote", "CutSeenText": "{name} has already seen this cutscene - Skip works right away, without a vote",
		"RejoinWaitText": "{name} lost the connection. Wait for them to rejoin, or play on alone? (Play on alone: ESC menu)", "RejoinReconnectText": "Connection to {name} lost - it is being rebuilt ... (Play on alone: ESC menu)", "AloneButtonText": "Play on alone", "AloneTipText": "Stop waiting for {name}: they can no longer rejoin this game", "MsgPlayingAlone": "You play on alone",
		"ReviveReadyText":  "Release to revive {name}",
		"DownSelfWaitText": "You are unconscious - you get up at the next cutscene", "DownPartnerWaitText": "{name} is unconscious until the next cutscene",
		"DownSelfText": "You are unconscious - {name} can revive you with a spell", "DownPartnerText": "{name} is unconscious - aim your wand at {name}, hold the spell, then release", "ReviveText": "Reviving {name}... {n}%", "MsgRevivedYou": "{name} revived you", "MsgYouRevived": "You revived {name}", "MsgBothDown": "Both unconscious - loading the last save",
		"MsgLeft":      "{name} left the game",
		"SkipVoteText": "{name} wants to skip the cutscene ({n}/2)", "SkipHintText": "press Skip to agree",
		"MsgWaiting": "Waiting for your partner...", "MsgConnected": "Connected with {name}",
		"MsgLost": "Connection to {name} lost", "MsgDisconnected": "Co-op disconnected",
		"MsgFollowing": "Following {name} to {map}", "MsgLumos": "{name} revealed a Lumos secret",
		"MsgPartnerHere": "{name} is here", "MsgPortFailed": "Co-op connection could not be opened",
		"UnstuckButtonText": "Unstuck", "UnstuckTipText": "Back to where you stood safely a few seconds ago", "ToFriendTipText": "Teleport to {name}", "MsgUnstuckNone": "No safe spot found", "MsgUnstuckBlocked": "Not possible right now", "MsgPartnerUnstuck": "{name} used Unstuck", "MsgPartnerToYou": "{name} teleported to you", "MsgFallenToPartner": "You fell and were brought to {name}", "MsgLockedToPartner": "The way is blocked: you were brought to {name}",
		"MsgUnstuckWait":     "still {n} s",
		"CooldownInfoText":   "cooldown {n} s",
		"QuickButtonText":    "Quick save",
		"QuickLoadText":      "Quick load",
		"QuickTipText":       "Saves the game for both of you, right here (not in a fight or a cutscene)",
		"MsgQuickSaved":      "Saved for both",
		"MsgQuickBlocked":    "Cannot save here right now",
		"LoadButtonText":     "Last save",
		"LoadTipText":        "Back to the last save, if something hangs. {name} has to agree within {n} s (same button).",
		"MsgLoadMine":        "Back to the last save? Waiting for {name} to agree ({n} s)",
		"MsgLoadPartner":     "{name} wants to go back to the last save. To agree: ESC, book button ({n} s)",
		"MsgLoadEnded":       "Vote ended: no load",
		"MsgLoadGo":          "Loading the last save",
		"LoadForceTipText":   "Click again to load now without waiting (host)",
		"MsgLoadForced":      "{name} (host) loads the last save for both",
		"MatchMeText":        "I play",
		"MatchPartnerText":   "{name} plays",
		"MatchChooseText":    "Who plays? Press ESC and choose ({n} s)",
		"MatchWaitText":      "Waiting for {name} to get here",
		"MatchPickedText":    "Chosen - waiting for {name} ({n} s)",
		"MatchWatchDuelText": "{name} is duelling - you are watching",
		"MatchWatchQuidText": "{name} is playing Quidditch - you are watching",
		"MatchWatchFlyText":  "{name} is flying the car - you are watching",
		"MsgMatchYou":        "You play - good luck!",
		"MsgQuidLeft":        "{name} left - loading the last save",
		"MsgVersion":         "Your partner has a different version of HP2 Coop - both need the same version",
		"MsgRejoinReload":    "Both games load the last shared save, so your worlds match",
	},
	"de": {
		"MsgUnstuckScene":   "Während einer Zwischensequenz nicht möglich",
		"MsgUnstuckDown":    "Nicht möglich, solange du bewusstlos bist - 'Zu {name} teleportieren' kann trotzdem helfen",
		"MsgUnstuckBoss":    "Während eines Bosskampfs nicht möglich",
		"CutBusyText":       "{name} ist noch beschäftigt - die Zwischensequenz startet danach von selbst",
		"AloneLoadTipText":  "Lädt den letzten Spielstand",
		"AloneWatchTipText": "Beendet den Koop mit {name} und lädt den letzten Spielstand",
		"AloneHintText":     "(Allein weiterspielen: ESC-Menü)",
		"MsgAskHost":        "{name} entscheidet jetzt, wann es nach {map} geht - geht zusammen hin", "MsgGuestWants": "{name} möchte nach {map} - geh selbst durch den Ausgang, um zuzustimmen",
		"RejoinBackText": "{name} ist zurück und steigt wieder ein - gleich geht es weiter",
		"PauseHintText":  "Pause für beide ({n} s) - weiter: Esc",
		"FirstJoinText":  "Warte auf {name} - das Spiel beginnt, sobald {name} beigetreten ist",
		"CutAloneText":   "Nur du siehst diese Zwischensequenz - Überspringen geht sofort, ohne Abstimmung", "CutSeenText": "{name} kennt diese Zwischensequenz schon - Überspringen geht sofort, ohne Abstimmung",
		"RejoinWaitText": "{name} hat die Verbindung verloren. Auf den Wiedereinstieg warten oder allein weiterspielen? (Allein weiterspielen: ESC-Menü)", "RejoinReconnectText": "Verbindung zu {name} unterbrochen - sie wird neu aufgebaut ... (Allein weiterspielen: ESC-Menü)", "AloneButtonText": "Allein weiterspielen", "AloneTipText": "Nicht mehr auf {name} warten: Ein Wiedereinstieg ist dann nicht mehr möglich", "MsgPlayingAlone": "Du spielst allein weiter",
		"ReviveReadyText":  "Loslassen, um {name} wiederzubeleben",
		"DownSelfWaitText": "Du bist bewusstlos - du stehst bei der nächsten Zwischensequenz wieder auf", "DownPartnerWaitText": "{name} ist bis zur nächsten Zwischensequenz bewusstlos",
		"DownSelfText": "Du bist bewusstlos - {name} kann dich mit einem Zauber wiederbeleben", "DownPartnerText": "{name} ist bewusstlos - ziel mit dem Zauberstab auf {name}, halte den Zauber und lass los", "ReviveText": "Belebe {name} wieder... {n} %", "MsgRevivedYou": "{name} hat dich wiederbelebt", "MsgYouRevived": "Du hast {name} wiederbelebt", "MsgBothDown": "Beide bewusstlos - der letzte Spielstand wird geladen",
		"MsgLeft":      "{name} hat das Spiel verlassen",
		"SkipVoteText": "{name} möchte die Zwischensequenz überspringen ({n}/2)", "SkipHintText": "zum Zustimmen Überspringen drücken",
		"MsgWaiting": "Warte auf deinen Mitspieler...", "MsgConnected": "Verbunden mit {name}",
		"MsgLost": "Verbindung zu {name} verloren", "MsgDisconnected": "Koop-Verbindung getrennt",
		"MsgFollowing": "Folge {name} nach {map}", "MsgLumos": "{name} hat ein Lumos-Geheimnis aufgedeckt",
		"MsgPartnerHere": "{name} ist da", "MsgPortFailed": "Koop-Verbindung konnte nicht geöffnet werden",
		"UnstuckButtonText": "Befreien", "UnstuckTipText": "Zurück zur sicheren Stelle von vor ein paar Sekunden", "ToFriendTipText": "Zu {name} teleportieren", "MsgUnstuckNone": "Keine sichere Stelle gefunden", "MsgUnstuckBlocked": "Gerade nicht möglich", "MsgPartnerUnstuck": "{name} hat sich befreit", "MsgPartnerToYou": "{name} hat sich zu dir teleportiert", "MsgFallenToPartner": "Du bist abgestürzt und wurdest zu {name} gebracht", "MsgLockedToPartner": "Der Weg ist versperrt: Du wurdest zu {name} gebracht",
		"MsgUnstuckWait":     "noch {n} s",
		"CooldownInfoText":   "Abklingzeit {n} s",
		"QuickButtonText":    "Schnellspeichern",
		"QuickLoadText":      "Schnellladen",
		"QuickTipText":       "Speichert das Spiel für euch beide, genau hier (nicht im Kampf und nicht in einer Zwischensequenz)",
		"MsgQuickSaved":      "Für beide gespeichert",
		"MsgQuickBlocked":    "Speichern geht hier gerade nicht",
		"LoadButtonText":     "Letzter Spielstand",
		"LoadTipText":        "Zurück zum letzten Spielstand, wenn etwas hängt. {name} muss innerhalb von {n} s zustimmen (gleicher Knopf).",
		"MsgLoadMine":        "Zurück zum letzten Spielstand? Warte auf die Zustimmung von {name} ({n} s)",
		"MsgLoadPartner":     "{name} möchte zurück zum letzten Spielstand. Zustimmen: ESC, Knopf mit dem Buch ({n} s)",
		"MsgLoadEnded":       "Abstimmung abgelaufen: es wird nicht geladen",
		"MsgLoadGo":          "Der letzte Spielstand wird geladen",
		"LoadForceTipText":   "Erneut klicken: sofort laden, ohne zu warten (Gastgeber)",
		"MsgLoadForced":      "{name} (Gastgeber) lädt den letzten Spielstand für beide",
		"MatchMeText":        "Ich spiele",
		"MatchPartnerText":   "{name} spielt",
		"MatchChooseText":    "Wer spielt? ESC drücken und wählen ({n} s)",
		"MatchWaitText":      "Warte, bis {name} hier ist",
		"MatchPickedText":    "Gewählt - warte auf {name} ({n} s)",
		"MatchWatchDuelText": "{name} duelliert sich - du schaust zu",
		"MatchWatchQuidText": "{name} spielt Quidditch - du schaust zu",
		"MatchWatchFlyText":  "{name} fliegt das Auto - du schaust zu",
		"MsgMatchYou":        "Du spielst - viel Glück!",
		"MsgQuidLeft":        "{name} ist weg - der letzte Spielstand wird geladen",
		"MsgVersion":         "Dein Mitspieler hat eine andere Version von HP2 Coop - ihr braucht beide dieselbe",
		"MsgRejoinReload":    "Beide Spiele laden den letzten gemeinsamen Spielstand, damit eure Welten gleich sind",
	},
	"fr": {
		"MsgUnstuckScene":   "Impossible pendant une cinématique",
		"MsgUnstuckDown":    "Impossible tant que tu es inconscient - 'Se téléporter vers {name}' peut quand même aider",
		"MsgUnstuckBoss":    "Impossible pendant un combat de boss",
		"CutBusyText":       "{name} est encore occupé - la cinématique démarre ensuite toute seule",
		"AloneLoadTipText":  "Charge la dernière sauvegarde",
		"AloneWatchTipText": "Met fin à la coop avec {name} et charge la dernière sauvegarde",
		"AloneHintText":     "(Continuer seul : menu Échap)",
		"MsgAskHost":        "C'est maintenant {name} qui décide quand aller vers {map} - allez-y ensemble", "MsgGuestWants": "{name} veut aller vers {map} - passe toi-même la sortie pour accepter",
		"RejoinBackText": "{name} est de retour et rejoint la partie - ça reprend dans un instant",
		"PauseHintText":  "Pause pour les deux ({n} s) - reprendre : Échap",
		"FirstJoinText":  "En attente de {name} - la partie commence dès que {name} t'a rejoint",
		"CutAloneText":   "Tu es seul à regarder cette cinématique - Passer fonctionne tout de suite, sans vote", "CutSeenText": "{name} a déjà vu cette cinématique - Passer fonctionne tout de suite, sans vote",
		"RejoinWaitText": "{name} a perdu la connexion. Attendre son retour ou continuer seul ? (Continuer seul : menu Échap)", "RejoinReconnectText": "Connexion avec {name} interrompue - rétablissement en cours ... (Continuer seul : menu Échap)", "AloneButtonText": "Continuer seul", "AloneTipText": "Ne plus attendre {name} : il ne pourra plus rejoindre cette partie", "MsgPlayingAlone": "Tu continues seul",
		"ReviveReadyText":  "Relâche pour réanimer {name}",
		"DownSelfWaitText": "Tu es inconscient - tu te relèves à la prochaine cinématique", "DownPartnerWaitText": "{name} est inconscient jusqu'à la prochaine cinématique",
		"DownSelfText": "Tu es inconscient - {name} peut te réanimer avec un sort", "DownPartnerText": "{name} est inconscient - vise {name} avec ta baguette, maintiens le sort puis relâche", "ReviveText": "Réanimation de {name}... {n} %", "MsgRevivedYou": "{name} t'a réanimé", "MsgYouRevived": "Tu as réanimé {name}", "MsgBothDown": "Tous les deux inconscients - chargement de la dernière sauvegarde",
		"MsgLeft":      "{name} a quitté la partie",
		"SkipVoteText": "{name} veut passer la cinématique ({n}/2)", "SkipHintText": "appuie sur Passer pour accepter",
		"MsgWaiting": "En attente de ton partenaire...", "MsgConnected": "Connecté avec {name}",
		"MsgLost": "Connexion avec {name} perdue", "MsgDisconnected": "Coop déconnectée",
		"MsgFollowing": "Tu suis {name} vers {map}", "MsgLumos": "{name} a révélé un secret Lumos",
		"MsgPartnerHere": "{name} est là", "MsgPortFailed": "Impossible d'ouvrir la connexion coop",
		"UnstuckButtonText": "Débloquer", "UnstuckTipText": "Retour à l'endroit sûr d'il y a quelques secondes", "ToFriendTipText": "Se téléporter vers {name}", "MsgUnstuckNone": "Aucun endroit sûr trouvé", "MsgUnstuckBlocked": "Impossible pour le moment", "MsgPartnerUnstuck": "{name} s'est débloqué", "MsgPartnerToYou": "{name} s'est téléporté vers toi", "MsgFallenToPartner": "Tu es tombé et as été ramené vers {name}", "MsgLockedToPartner": "Le passage s'est fermé : tu as été amené vers {name}",
		"MsgUnstuckWait":     "encore {n} s",
		"CooldownInfoText":   "temps de recharge {n} s",
		"QuickButtonText":    "Sauvegarde rapide",
		"QuickLoadText":      "Chargement rapide",
		"QuickTipText":       "Sauvegarde la partie pour vous deux, ici même (pas en combat ni pendant une cinématique)",
		"MsgQuickSaved":      "Sauvegardé pour vous deux",
		"MsgQuickBlocked":    "Impossible de sauvegarder ici pour le moment",
		"LoadButtonText":     "Dernière sauvegarde",
		"LoadTipText":        "Retour à la dernière sauvegarde si quelque chose bloque. {name} doit accepter dans les {n} s (même bouton).",
		"MsgLoadMine":        "Retour à la dernière sauvegarde ? En attente de l'accord de {name} ({n} s)",
		"MsgLoadPartner":     "{name} veut revenir à la dernière sauvegarde. Pour accepter : Échap, bouton du livre ({n} s)",
		"MsgLoadEnded":       "Vote terminé : pas de chargement",
		"MsgLoadGo":          "Chargement de la dernière sauvegarde",
		"LoadForceTipText":   "Cliquer à nouveau : charger tout de suite sans attendre (hôte)",
		"MsgLoadForced":      "{name} (hôte) charge la dernière sauvegarde pour les deux",
		"MatchMeText":        "Je joue",
		"MatchPartnerText":   "{name} joue",
		"MatchChooseText":    "Qui joue ? Appuie sur Échap et choisis ({n} s)",
		"MatchWaitText":      "En attente de {name}",
		"MatchPickedText":    "Choisi - en attente de {name} ({n} s)",
		"MatchWatchDuelText": "{name} est en duel - tu regardes",
		"MatchWatchQuidText": "{name} joue au Quidditch - tu regardes",
		"MatchWatchFlyText":  "{name} pilote la voiture - tu regardes",
		"MsgMatchYou":        "À toi de jouer - bonne chance !",
		"MsgQuidLeft":        "{name} a quitté la partie - chargement de la dernière sauvegarde",
		"MsgVersion":         "Ton partenaire a une autre version de HP2 Coop - il vous faut la même version",
		"MsgRejoinReload":    "Les deux jeux chargent la dernière sauvegarde commune pour que vos mondes soient identiques",
	},
	"es": {
		"MsgUnstuckScene":   "No es posible durante una cinemática",
		"MsgUnstuckDown":    "No es posible mientras estás inconsciente - 'Teletransportarse junto a {name}' aún puede ayudar",
		"MsgUnstuckBoss":    "No es posible durante un combate contra un jefe",
		"CutBusyText":       "{name} aún está ocupado - la cinemática empieza sola después",
		"AloneLoadTipText":  "Carga la última partida guardada",
		"AloneWatchTipText": "Termina el cooperativo con {name} y carga la última partida guardada",
		"AloneHintText":     "(Seguir jugando solo: menú Esc)",
		"MsgAskHost":        "Ahora {name} decide cuándo ir a {map} - id juntos", "MsgGuestWants": "{name} quiere ir a {map} - cruza tú la salida para aceptar",
		"RejoinBackText": "{name} ha vuelto y se está uniendo - la partida sigue en un momento",
		"PauseHintText":  "Pausa para ambos ({n} s) - seguir: Esc",
		"FirstJoinText":  "Esperando a {name} - la partida empieza en cuanto {name} se una",
		"CutAloneText":   "Solo tú ves esta cinemática - Saltar funciona al momento, sin votación", "CutSeenText": "{name} ya ha visto esta cinemática - Saltar funciona al momento, sin votación",
		"RejoinWaitText": "{name} ha perdido la conexión. ¿Esperar a que vuelva o seguir jugando solo? (Seguir jugando solo: menú Esc)", "RejoinReconnectText": "Conexión con {name} perdida - se está restableciendo ... (Seguir jugando solo: menú Esc)", "AloneButtonText": "Seguir jugando solo", "AloneTipText": "Dejar de esperar a {name}: ya no podrá volver a esta partida", "MsgPlayingAlone": "Sigues jugando solo",
		"ReviveReadyText":  "Suelta para reanimar a {name}",
		"DownSelfWaitText": "Estás inconsciente - te levantas en la siguiente cinemática", "DownPartnerWaitText": "{name} está inconsciente hasta la siguiente cinemática",
		"DownSelfText": "Estás inconsciente - {name} puede reanimarte con un hechizo", "DownPartnerText": "{name} está inconsciente - apunta a {name} con la varita, mantén el hechizo y suelta", "ReviveText": "Reanimando a {name}... {n} %", "MsgRevivedYou": "{name} te ha reanimado", "MsgYouRevived": "Has reanimado a {name}", "MsgBothDown": "Ambos inconscientes - cargando la última partida guardada",
		"MsgLeft":      "{name} ha salido de la partida",
		"SkipVoteText": "{name} quiere saltar la cinemática ({n}/2)", "SkipHintText": "pulsa Saltar para aceptar",
		"MsgWaiting": "Esperando a tu compañero...", "MsgConnected": "Conectado con {name}",
		"MsgLost": "Conexión con {name} perdida", "MsgDisconnected": "Modo cooperativo desconectado",
		"MsgFollowing": "Siguiendo a {name} a {map}", "MsgLumos": "{name} ha revelado un secreto Lumos",
		"MsgPartnerHere": "{name} está aquí", "MsgPortFailed": "No se pudo abrir la conexión cooperativa",
		"UnstuckButtonText": "Desatascar", "UnstuckTipText": "Volver al lugar seguro de hace unos segundos", "ToFriendTipText": "Teletransportarse junto a {name}", "MsgUnstuckNone": "No se encontró un lugar seguro", "MsgUnstuckBlocked": "No es posible ahora", "MsgPartnerUnstuck": "{name} se ha desatascado", "MsgPartnerToYou": "{name} se ha teletransportado junto a ti", "MsgFallenToPartner": "Te caíste y te han llevado junto a {name}", "MsgLockedToPartner": "El paso se cerró: te han llevado junto a {name}",
		"MsgUnstuckWait":     "faltan {n} s",
		"CooldownInfoText":   "recarga {n} s",
		"QuickButtonText":    "Guardado rápido",
		"QuickLoadText":      "Carga rápida",
		"QuickTipText":       "Guarda la partida para los dos, aquí mismo (no en un combate ni en una escena)",
		"MsgQuickSaved":      "Guardado para los dos",
		"MsgQuickBlocked":    "Ahora no se puede guardar aquí",
		"LoadButtonText":     "Última partida guardada",
		"LoadTipText":        "Volver a la última partida guardada si algo se bloquea. {name} debe aceptar en {n} s (mismo botón).",
		"MsgLoadMine":        "¿Volver a la última partida guardada? Esperando a que {name} acepte ({n} s)",
		"MsgLoadPartner":     "{name} quiere volver a la última partida guardada. Para aceptar: Esc, botón del libro ({n} s)",
		"MsgLoadEnded":       "Votación terminada: no se carga",
		"MsgLoadGo":          "Cargando la última partida guardada",
		"LoadForceTipText":   "Vuelve a pulsar: cargar ya sin esperar (anfitrión)",
		"MsgLoadForced":      "{name} (anfitrión) carga la última partida guardada para los dos",
		"MatchMeText":        "Juego yo",
		"MatchPartnerText":   "Juega {name}",
		"MatchChooseText":    "¿Quién juega? Pulsa Esc y elige ({n} s)",
		"MatchWaitText":      "Esperando a {name}",
		"MatchPickedText":    "Elegido - esperando a {name} ({n} s)",
		"MatchWatchDuelText": "{name} está en un duelo - estás mirando",
		"MatchWatchQuidText": "{name} está jugando al quidditch - estás mirando",
		"MatchWatchFlyText":  "{name} está pilotando el coche - estás mirando",
		"MsgMatchYou":        "Juegas tú - ¡suerte!",
		"MsgQuidLeft":        "{name} se ha ido - cargando la última partida guardada",
		"MsgVersion":         "Tu compañero tiene otra versión de HP2 Coop - necesitáis la misma versión",
		"MsgRejoinReload":    "Los dos juegos cargan la última partida guardada en común para que vuestros mundos coincidan",
	},
	"it": {
		"MsgUnstuckScene":   "Non è possibile durante una scena",
		"MsgUnstuckDown":    "Non è possibile finché sei svenuto - 'Teletrasportati da {name}' può comunque aiutare",
		"MsgUnstuckBoss":    "Non è possibile durante lo scontro con un boss",
		"CutBusyText":       "{name} è ancora impegnato - poi la scena parte da sola",
		"AloneLoadTipText":  "Carica l'ultimo salvataggio",
		"AloneWatchTipText": "Termina la cooperativa con {name} e carica l'ultimo salvataggio",
		"AloneHintText":     "(Continua da solo: menu Esc)",
		"MsgAskHost":        "Ora è {name} a decidere quando andare verso {map} - andateci insieme", "MsgGuestWants": "{name} vuole andare verso {map} - attraversa tu l'uscita per accettare",
		"RejoinBackText": "{name} è di nuovo qui e sta rientrando - si riprende tra un attimo",
		"PauseHintText":  "Pausa per entrambi ({n} s) - per continuare: Esc",
		"FirstJoinText":  "In attesa di {name} - la partita inizia appena {name} si unisce",
		"CutAloneText":   "Solo tu stai guardando questa scena - Salta funziona subito, senza voto", "CutSeenText": "{name} ha già visto questa scena - Salta funziona subito, senza voto",
		"RejoinWaitText": "{name} ha perso la connessione. Aspettare che rientri o continuare da solo? (Continua da solo: menu Esc)", "RejoinReconnectText": "Connessione con {name} interrotta - la sto ristabilendo ... (Continua da solo: menu Esc)", "AloneButtonText": "Continua da solo", "AloneTipText": "Non aspettare più {name}: non potrà più rientrare in questa partita", "MsgPlayingAlone": "Continui da solo",
		"ReviveReadyText":  "Rilascia per rianimare {name}",
		"DownSelfWaitText": "Sei svenuto - ti rialzi alla prossima scena", "DownPartnerWaitText": "{name} è svenuto fino alla prossima scena",
		"DownSelfText": "Sei svenuto - {name} può rianimarti con un incantesimo", "DownPartnerText": "{name} è svenuto - punta la bacchetta su {name}, tieni premuto e poi rilascia", "ReviveText": "Rianimazione di {name}... {n}%", "MsgRevivedYou": "{name} ti ha rianimato", "MsgYouRevived": "Hai rianimato {name}", "MsgBothDown": "Entrambi svenuti - caricamento dell'ultimo salvataggio",
		"MsgLeft":      "{name} ha lasciato la partita",
		"SkipVoteText": "{name} vuole saltare la scena ({n}/2)", "SkipHintText": "premi Salta per accettare",
		"MsgWaiting": "In attesa del tuo compagno...", "MsgConnected": "Connesso con {name}",
		"MsgLost": "Connessione con {name} persa", "MsgDisconnected": "Coop disconnessa",
		"MsgFollowing": "Stai seguendo {name} verso {map}", "MsgLumos": "{name} ha svelato un segreto Lumos",
		"MsgPartnerHere": "{name} è qui", "MsgPortFailed": "Impossibile aprire la connessione coop",
		"UnstuckButtonText": "Sblocca", "UnstuckTipText": "Torna al punto sicuro di pochi secondi fa", "ToFriendTipText": "Teletrasportati da {name}", "MsgUnstuckNone": "Nessun punto sicuro trovato", "MsgUnstuckBlocked": "Non è possibile ora", "MsgPartnerUnstuck": "{name} si è sbloccato", "MsgPartnerToYou": "{name} si è teletrasportato da te", "MsgFallenToPartner": "Sei caduto e sei stato portato da {name}", "MsgLockedToPartner": "Il passaggio si è chiuso: sei stato portato da {name}",
		"MsgUnstuckWait":     "ancora {n} s",
		"CooldownInfoText":   "ricarica {n} s",
		"QuickButtonText":    "Salvataggio rapido",
		"QuickLoadText":      "Caricamento rapido",
		"QuickTipText":       "Salva la partita per entrambi, proprio qui (non in combattimento né durante una scena)",
		"MsgQuickSaved":      "Salvato per entrambi",
		"MsgQuickBlocked":    "Ora non è possibile salvare qui",
		"LoadButtonText":     "Ultimo salvataggio",
		"LoadTipText":        "Torna all'ultimo salvataggio se qualcosa si blocca. {name} deve accettare entro {n} s (stesso pulsante).",
		"MsgLoadMine":        "Tornare all'ultimo salvataggio? In attesa che {name} accetti ({n} s)",
		"MsgLoadPartner":     "{name} vuole tornare all'ultimo salvataggio. Per accettare: Esc, pulsante del libro ({n} s)",
		"MsgLoadEnded":       "Votazione scaduta: nessun caricamento",
		"MsgLoadGo":          "Caricamento dell'ultimo salvataggio",
		"LoadForceTipText":   "Clicca di nuovo: carica subito senza aspettare (host)",
		"MsgLoadForced":      "{name} (host) carica l'ultimo salvataggio per entrambi",
		"MatchMeText":        "Gioco io",
		"MatchPartnerText":   "Gioca {name}",
		"MatchChooseText":    "Chi gioca? Premi Esc e scegli ({n} s)",
		"MatchWaitText":      "In attesa di {name}",
		"MatchPickedText":    "Scelto - in attesa di {name} ({n} s)",
		"MatchWatchDuelText": "{name} è in duello - stai guardando",
		"MatchWatchQuidText": "{name} sta giocando a Quidditch - stai guardando",
		"MatchWatchFlyText":  "{name} sta pilotando l'auto - stai guardando",
		"MsgMatchYou":        "Giochi tu - buona fortuna!",
		"MsgQuidLeft":        "{name} ha lasciato il gioco - caricamento dell'ultimo salvataggio",
		"MsgVersion":         "Il tuo compagno ha un'altra versione di HP2 Coop - serve la stessa versione",
		"MsgRejoinReload":    "Entrambi i giochi caricano l'ultimo salvataggio comune, così i vostri mondi coincidono",
	},
	"pl": {
		"MsgUnstuckScene":   "Niemozliwe podczas scenki",
		"MsgUnstuckDown":    "Niemozliwe, gdy lezysz nieprzytomnie - 'Teleportuj sie do {name}' nadal moze pomoc",
		"MsgUnstuckBoss":    "Niemozliwe podczas walki z bossem",
		"CutBusyText":       "{name} jest jeszcze zajety - scenka zacznie sie potem sama",
		"AloneLoadTipText":  "Wczytuje ostatni zapis",
		"AloneWatchTipText": "Konczy co-op z {name} i wczytuje ostatni zapis",
		"AloneHintText":     "(Graj dalej sam: menu Esc)",
		"MsgAskHost":        "Teraz {name} decyduje, kiedy isc do {map} - idzcie tam razem", "MsgGuestWants": "{name} chce isc do {map} - przejdz przez wyjscie, aby sie zgodzic",
		"RejoinBackText": "{name} jest z powrotem i dolacza - gra zaraz ruszy dalej",
		"PauseHintText":  "Pauza dla obu ({n} s) - dalej: Esc",
		"FirstJoinText":  "Czekam na {name} - gra zacznie sie, gdy {name} dolaczy",
		"CutAloneText":   "Tylko ty ogladasz te scenke - Pomin dziala od razu, bez glosowania", "CutSeenText": "{name} widzial juz te scenke - Pomin dziala od razu, bez glosowania",
		"RejoinWaitText": "{name} utracil polaczenie. Czekac na jego powrot czy grac dalej samemu? (Graj dalej sam: menu Esc)", "RejoinReconnectText": "Polaczenie z {name} przerwane - trwa ponowne laczenie ... (Graj dalej sam: menu Esc)", "AloneButtonText": "Graj dalej sam", "AloneTipText": "Nie czekaj juz na {name}: nie bedzie mogl wrocic do tej gry", "MsgPlayingAlone": "Grasz dalej sam",
		"ReviveReadyText":  "Pusc, aby ocucic {name}",
		"DownSelfWaitText": "Jestes nieprzytomny - wstaniesz przy nastepnej scence", "DownPartnerWaitText": "{name} jest nieprzytomny do nastepnej scenki",
		"DownSelfText": "Jestes nieprzytomny - {name} moze cie ocucic zakleciem", "DownPartnerText": "{name} jest nieprzytomny - wyceluj w {name} rozdzka, przytrzymaj zaklecie i pusc", "ReviveText": "Cucenie {name}... {n}%", "MsgRevivedYou": "{name} cie ocucil", "MsgYouRevived": "Ocuciles {name}", "MsgBothDown": "Oboje nieprzytomni - wczytywanie ostatniego zapisu",
		"MsgLeft":      "{name} opuscil gre",
		"SkipVoteText": "{name} chce pominac scenke ({n}/2)", "SkipHintText": "nacisnij Pomin, aby sie zgodzic",
		"MsgWaiting": "Czekanie na partnera...", "MsgConnected": "Polaczono z {name}",
		"MsgLost": "Utracono polaczenie z {name}", "MsgDisconnected": "Rozlaczono co-op",
		"MsgFollowing": "Podazasz za {name} do {map}", "MsgLumos": "{name} odkryl sekret Lumos",
		"MsgPartnerHere": "{name} jest tutaj", "MsgPortFailed": "Nie udalo sie otworzyc polaczenia co-op",
		"UnstuckButtonText": "Odblokuj", "UnstuckTipText": "Powrot do bezpiecznego miejsca sprzed kilku sekund", "ToFriendTipText": "Teleportuj sie do {name}", "MsgUnstuckNone": "Nie znaleziono bezpiecznego miejsca", "MsgUnstuckBlocked": "Teraz niemozliwe", "MsgPartnerUnstuck": "{name} uzyl opcji Odblokuj", "MsgPartnerToYou": "{name} teleportowal sie do ciebie", "MsgFallenToPartner": "Spadles i zostales przeniesiony do {name}", "MsgLockedToPartner": "Przejscie sie zamknelo: przeniesiono cie do {name}",
		"MsgUnstuckWait":     "jeszcze {n} s",
		"CooldownInfoText":   "odnowienie {n} s",
		"QuickButtonText":    "Szybki zapis",
		"QuickLoadText":      "Szybkie wczytanie",
		"QuickTipText":       "Zapisuje gre dla was obojga, dokladnie tutaj (nie w walce ani w przerywniku)",
		"MsgQuickSaved":      "Zapisano dla obojga",
		"MsgQuickBlocked":    "Teraz nie mozna tu zapisac",
		"LoadButtonText":     "Ostatni zapis",
		"LoadTipText":        "Powrot do ostatniego zapisu, gdy cos sie zawiesi. {name} musi sie zgodzic w ciagu {n} s (ten sam przycisk).",
		"MsgLoadMine":        "Wrocic do ostatniego zapisu? Czekam na zgode gracza {name} ({n} s)",
		"MsgLoadPartner":     "{name} chce wrocic do ostatniego zapisu. Aby sie zgodzic: Esc, przycisk z ksiazka ({n} s)",
		"MsgLoadEnded":       "Glosowanie zakonczone: bez wczytywania",
		"MsgLoadGo":          "Wczytywanie ostatniego zapisu",
		"LoadForceTipText":   "Kliknij ponownie: wczytaj od razu, bez czekania (gospodarz)",
		"MsgLoadForced":      "{name} (gospodarz) wczytuje ostatni zapis dla obu",
		"MatchMeText":        "Ja gram",
		"MatchPartnerText":   "{name} gra",
		"MatchChooseText":    "Kto gra? Nacisnij Esc i wybierz ({n} s)",
		"MatchWaitText":      "Czekam na {name}",
		"MatchPickedText":    "Wybrano - czekam na {name} ({n} s)",
		"MatchWatchDuelText": "{name} toczy pojedynek - ogladasz",
		"MatchWatchQuidText": "{name} gra w quidditcha - ogladasz",
		"MatchWatchFlyText":  "{name} leci samochodem - ogladasz",
		"MsgMatchYou":        "Ty grasz - powodzenia!",
		"MsgQuidLeft":        "Brak gracza {name} - wczytywanie ostatniego zapisu",
		"MsgVersion":         "Twoj partner ma inna wersje HP2 Coop - oboje potrzebujecie tej samej",
		"MsgRejoinReload":    "Obie gry wczytuja ostatni wspolny zapis, aby wasze swiaty byly takie same",
	},
	"pt": {
		"MsgUnstuckScene":   "Não é possível durante uma cena",
		"MsgUnstuckDown":    "Não é possível enquanto você está inconsciente - 'Teletransportar até {name}' ainda pode ajudar",
		"MsgUnstuckBoss":    "Não é possível durante uma luta contra um chefe",
		"CutBusyText":       "{name} ainda está ocupado - a cena começa sozinha depois",
		"AloneLoadTipText":  "Carrega o último jogo salvo",
		"AloneWatchTipText": "Termina o coop com {name} e carrega o último jogo salvo",
		"AloneHintText":     "(Continuar jogando sozinho: menu Esc)",
		"MsgAskHost":        "Agora {name} decide quando ir para {map} - vão juntos", "MsgGuestWants": "{name} quer ir para {map} - passe você também pela saída para aceitar",
		"RejoinBackText": "{name} voltou e está entrando de novo - o jogo continua em instantes",
		"PauseHintText":  "Pausa para os dois ({n} s) - continuar: Esc",
		"FirstJoinText":  "Esperando {name} - o jogo começa assim que {name} entrar",
		"CutAloneText":   "Só você está vendo esta cena - Pular funciona na hora, sem votação", "CutSeenText": "{name} já viu esta cena - Pular funciona na hora, sem votação",
		"RejoinWaitText": "{name} perdeu a conexão. Esperar a volta dele ou continuar jogando sozinho? (Continuar jogando sozinho: menu Esc)", "RejoinReconnectText": "Conexão com {name} perdida - ela está sendo restabelecida ... (Continuar jogando sozinho: menu Esc)", "AloneButtonText": "Continuar jogando sozinho", "AloneTipText": "Parar de esperar por {name}: ele não poderá mais voltar para esta partida", "MsgPlayingAlone": "Você continua jogando sozinho",
		"ReviveReadyText":  "Solte para reanimar {name}",
		"DownSelfWaitText": "Você está inconsciente - você se levanta na próxima cena", "DownPartnerWaitText": "{name} está inconsciente até a próxima cena",
		"DownSelfText": "Você está inconsciente - {name} pode te reanimar com um feitiço", "DownPartnerText": "{name} está inconsciente - aponte a varinha para {name}, segure o feitiço e solte", "ReviveText": "Reanimando {name}... {n}%", "MsgRevivedYou": "{name} reanimou você", "MsgYouRevived": "Você reanimou {name}", "MsgBothDown": "Ambos inconscientes - carregando o último jogo salvo",
		"MsgLeft":      "{name} saiu do jogo",
		"SkipVoteText": "{name} quer pular a cena ({n}/2)", "SkipHintText": "aperte Pular para concordar",
		"MsgWaiting": "Esperando seu parceiro...", "MsgConnected": "Conectado com {name}",
		"MsgLost": "Conexão com {name} perdida", "MsgDisconnected": "Coop desconectado",
		"MsgFollowing": "Seguindo {name} para {map}", "MsgLumos": "{name} revelou um segredo Lumos",
		"MsgPartnerHere": "{name} está aqui", "MsgPortFailed": "Não foi possível abrir a conexão coop",
		"UnstuckButtonText": "Desbloquear", "UnstuckTipText": "Voltar ao lugar seguro de alguns segundos atrás", "ToFriendTipText": "Teletransportar até {name}", "MsgUnstuckNone": "Nenhum lugar seguro encontrado", "MsgUnstuckBlocked": "Agora não é possível", "MsgPartnerUnstuck": "{name} se desbloqueou", "MsgPartnerToYou": "{name} se teletransportou até você", "MsgFallenToPartner": "Você caiu e foi levado até {name}", "MsgLockedToPartner": "A passagem se fechou: você foi levado até {name}",
		"MsgUnstuckWait":     "faltam {n} s",
		"CooldownInfoText":   "recarga {n} s",
		"QuickButtonText":    "Salvamento rápido",
		"QuickLoadText":      "Carregamento rápido",
		"QuickTipText":       "Salva o jogo para vocês dois, aqui mesmo (não em combate nem em uma cena)",
		"MsgQuickSaved":      "Salvo para os dois",
		"MsgQuickBlocked":    "Não é possível salvar aqui agora",
		"LoadButtonText":     "Último jogo salvo",
		"LoadTipText":        "Voltar ao último jogo salvo se algo travar. {name} precisa concordar em {n} s (mesmo botão).",
		"MsgLoadMine":        "Voltar ao último jogo salvo? Aguardando {name} concordar ({n} s)",
		"MsgLoadPartner":     "{name} quer voltar ao último jogo salvo. Para concordar: Esc, botão do livro ({n} s)",
		"MsgLoadEnded":       "Votação encerrada: nada é carregado",
		"MsgLoadGo":          "Carregando o último jogo salvo",
		"LoadForceTipText":   "Clique de novo: carregar já, sem esperar (anfitrião)",
		"MsgLoadForced":      "{name} (anfitrião) carrega o último jogo salvo para os dois",
		"MatchMeText":        "Eu jogo",
		"MatchPartnerText":   "{name} joga",
		"MatchChooseText":    "Quem joga? Pressione Esc e escolha ({n} s)",
		"MatchWaitText":      "Aguardando {name}",
		"MatchPickedText":    "Escolhido - aguardando {name} ({n} s)",
		"MatchWatchDuelText": "{name} está em um duelo - você está assistindo",
		"MatchWatchQuidText": "{name} está jogando quadribol - você está assistindo",
		"MatchWatchFlyText":  "{name} está pilotando o carro - você está assistindo",
		"MsgMatchYou":        "Você joga - boa sorte!",
		"MsgQuidLeft":        "{name} saiu - carregando o último jogo salvo",
		"MsgVersion":         "Seu parceiro tem outra versão do HP2 Coop - vocês precisam da mesma versão",
		"MsgRejoinReload":    "Os dois jogos carregam o último jogo salvo em conjunto para que os mundos fiquem iguais",
	},
	"nl": {
		"MsgUnstuckScene":   "Niet mogelijk tijdens een tussenscène",
		"MsgUnstuckDown":    "Niet mogelijk zolang je bewusteloos bent - 'Teleporteer naar {name}' kan nog wel helpen",
		"MsgUnstuckBoss":    "Niet mogelijk tijdens een baasgevecht",
		"CutBusyText":       "{name} is nog bezig - de tussenscène start daarna vanzelf",
		"AloneLoadTipText":  "Laadt de laatste save",
		"AloneWatchTipText": "Beëindigt de co-op met {name} en laadt de laatste save",
		"AloneHintText":     "(Alleen verder spelen: Esc-menu)",
		"MsgAskHost":        "{name} bepaalt nu wanneer jullie naar {map} gaan - ga er samen heen", "MsgGuestWants": "{name} wil naar {map} - ga zelf door de uitgang om akkoord te gaan",
		"RejoinBackText": "{name} is terug en doet weer mee - het spel gaat zo verder",
		"PauseHintText":  "Pauze voor beiden ({n} s) - verder: Esc",
		"FirstJoinText":  "Wachten op {name} - het spel begint zodra {name} meedoet",
		"CutAloneText":   "Alleen jij kijkt naar deze tussenscène - Overslaan werkt meteen, zonder stemming", "CutSeenText": "{name} heeft deze tussenscène al gezien - Overslaan werkt meteen, zonder stemming",
		"RejoinWaitText": "{name} is de verbinding kwijt. Wachten tot {name} terugkomt of alleen verder spelen? (Alleen verder spelen: Esc-menu)", "RejoinReconnectText": "Verbinding met {name} verbroken - er wordt opnieuw verbonden ... (Alleen verder spelen: Esc-menu)", "AloneButtonText": "Alleen verder spelen", "AloneTipText": "Niet meer op {name} wachten: {name} kan dan niet meer deelnemen aan dit spel", "MsgPlayingAlone": "Je speelt alleen verder",
		"ReviveReadyText":  "Loslaten om {name} te reanimeren",
		"DownSelfWaitText": "Je bent bewusteloos - je staat op bij de volgende tussenscène", "DownPartnerWaitText": "{name} is bewusteloos tot de volgende tussenscène",
		"DownSelfText": "Je bent bewusteloos - {name} kan je met een spreuk reanimeren", "DownPartnerText": "{name} is bewusteloos - richt je toverstok op {name}, houd de spreuk vast en laat los", "ReviveText": "{name} reanimeren... {n}%", "MsgRevivedYou": "{name} heeft je gereanimeerd", "MsgYouRevived": "Je hebt {name} gereanimeerd", "MsgBothDown": "Allebei bewusteloos - laatste opgeslagen spel wordt geladen",
		"MsgLeft":      "{name} heeft het spel verlaten",
		"SkipVoteText": "{name} wil de tussenscène overslaan ({n}/2)", "SkipHintText": "druk op Overslaan om akkoord te gaan",
		"MsgWaiting": "Wachten op je partner...", "MsgConnected": "Verbonden met {name}",
		"MsgLost": "Verbinding met {name} verbroken", "MsgDisconnected": "Co-op verbroken",
		"MsgFollowing": "Je volgt {name} naar {map}", "MsgLumos": "{name} heeft een Lumos-geheim onthuld",
		"MsgPartnerHere": "{name} is er", "MsgPortFailed": "Co-op-verbinding kon niet worden geopend",
		"UnstuckButtonText": "Losmaken", "UnstuckTipText": "Terug naar de veilige plek van een paar seconden geleden", "ToFriendTipText": "Teleporteer naar {name}", "MsgUnstuckNone": "Geen veilige plek gevonden", "MsgUnstuckBlocked": "Nu niet mogelijk", "MsgPartnerUnstuck": "{name} heeft zich losgemaakt", "MsgPartnerToYou": "{name} teleporteerde naar jou", "MsgFallenToPartner": "Je bent gevallen en naar {name} gebracht", "MsgLockedToPartner": "De doorgang is dicht: je bent naar {name} gebracht",
		"MsgUnstuckWait":     "nog {n} s",
		"CooldownInfoText":   "afkoeltijd {n} s",
		"QuickButtonText":    "Snel opslaan",
		"QuickLoadText":      "Snel laden",
		"QuickTipText":       "Slaat het spel voor jullie allebei op, precies hier (niet in een gevecht of tussenfilmpje)",
		"MsgQuickSaved":      "Voor allebei opgeslagen",
		"MsgQuickBlocked":    "Opslaan kan hier nu niet",
		"LoadButtonText":     "Laatste opslag",
		"LoadTipText":        "Terug naar de laatste opslag als er iets vastloopt. {name} moet binnen {n} s akkoord gaan (zelfde knop).",
		"MsgLoadMine":        "Terug naar de laatste opslag? Wachten tot {name} akkoord gaat ({n} s)",
		"MsgLoadPartner":     "{name} wil terug naar de laatste opslag. Akkoord: Esc, knop met het boek ({n} s)",
		"MsgLoadEnded":       "Stemming afgelopen: er wordt niet geladen",
		"MsgLoadGo":          "De laatste opslag wordt geladen",
		"LoadForceTipText":   "Klik nogmaals: meteen laden zonder te wachten (host)",
		"MsgLoadForced":      "{name} (host) laadt de laatste opslag voor jullie allebei",
		"MatchMeText":        "Ik speel",
		"MatchPartnerText":   "{name} speelt",
		"MatchChooseText":    "Wie speelt? Druk op Esc en kies ({n} s)",
		"MatchWaitText":      "Wachten op {name}",
		"MatchPickedText":    "Gekozen - wachten op {name} ({n} s)",
		"MatchWatchDuelText": "{name} is aan het duelleren - jij kijkt toe",
		"MatchWatchQuidText": "{name} speelt Zwerkbal - jij kijkt toe",
		"MatchWatchFlyText":  "{name} vliegt de auto - jij kijkt toe",
		"MsgMatchYou":        "Jij speelt - succes!",
		"MsgQuidLeft":        "{name} is weg - de laatste opslag wordt geladen",
		"MsgVersion":         "Je partner heeft een andere versie van HP2 Coop - jullie hebben dezelfde nodig",
		"MsgRejoinReload":    "Beide spellen laden de laatste gezamenlijke opslag, zodat jullie werelden gelijk zijn",
	},
	"zh": {
		"MsgUnstuckScene":   "过场动画期间无法使用",
		"MsgUnstuckDown":    "昏迷时无法使用 - “传送到 {name}”仍可能有用",
		"MsgUnstuckBoss":    "首领战期间无法使用",
		"CutBusyText":       "{name} 还在忙 - 之后过场动画会自动开始",
		"AloneLoadTipText":  "读取最近的存档",
		"AloneWatchTipText": "结束与 {name} 的合作并读取最近的存档",
		"AloneHintText":     "（独自继续：ESC 菜单）",
		"MsgAskHost":        "现在由 {name} 决定何时前往 {map} - 请一起过去", "MsgGuestWants": "{name} 想前往 {map} - 你亲自走过出口即表示同意",
		"SkipVoteText":        "{name} 想跳过这段过场动画（{n}/2）",
		"SkipHintText":        "按“跳过”表示同意",
		"MsgWaiting":          "正在等待你的搭档……",
		"MsgConnected":        "已与 {name} 连接",
		"MsgLost":             "与 {name} 的连接已断开",
		"MsgDisconnected":     "合作模式已断开",
		"MsgFollowing":        "正在跟随 {name} 前往 {map}",
		"MsgLumos":            "{name} 发现了一个荧光闪烁秘密",
		"MsgPartnerHere":      "{name} 来了",
		"MsgPortFailed":       "无法建立合作连接",
		"MsgLeft":             "{name} 离开了游戏",
		"DownSelfText":        "你昏迷了 - {name} 可以用咒语复活你",
		"DownPartnerText":     "{name} 昏迷了 - 用魔杖对准 {name}，按住咒语后松开",
		"ReviveText":          "正在复活 {name}…… {n}%",
		"MsgRevivedYou":       "{name} 复活了你",
		"MsgYouRevived":       "你复活了 {name}",
		"MsgBothDown":         "两人都昏迷了 - 正在读取上一个存档",
		"DownSelfWaitText":    "你昏迷了 - 下一段过场动画时你会起身",
		"DownPartnerWaitText": "{name} 昏迷了，直到下一段过场动画",
		"ReviveReadyText":     "松开即可复活 {name}",
		"UnstuckButtonText":   "脱困",
		"UnstuckTipText":      "回到几秒前你安全站立的位置",
		"ToFriendTipText":     "传送到 {name} 身边",
		"MsgUnstuckNone":      "没有找到安全的位置",
		"MsgUnstuckBlocked":   "现在无法使用",
		"MsgPartnerUnstuck":   "{name} 使用了脱困",
		"MsgPartnerToYou":     "{name} 传送到了你身边",
		"MsgFallenToPartner":  "你摔下去了，已被带到 {name} 身边",
		"MsgLockedToPartner":  "通道已封闭，你已被带到 {name} 身边",
		"MsgUnstuckWait":      "还需 {n} 秒",
		"CooldownInfoText":    "冷却时间 {n} 秒",
		"QuickButtonText":     "快速存档",
		"QuickLoadText":       "快速读档",
		"QuickTipText":        "就在这里为你们两人存档（战斗或过场动画中不行）",
		"MsgQuickSaved":       "已为两人存档",
		"MsgQuickBlocked":     "现在无法在这里存档",
		"LoadButtonText":      "上一个存档",
		"LoadTipText":         "游戏卡住时回到上一个存档。{name} 需要在 {n} 秒内同意（同一个按钮）。",
		"MsgLoadMine":         "回到上一个存档？正在等待 {name} 同意（{n} 秒）",
		"MsgLoadPartner":      "{name} 想回到上一个存档。同意：按 Esc，点击书本按钮（{n} 秒）",
		"MsgLoadEnded":        "投票已结束：不读档",
		"MsgLoadGo":           "正在读取上一个存档",
		"LoadForceTipText":    "再次点击：立即读档，无需等待（房主）",
		"MsgLoadForced":       "{name}（房主）为双方读取上一个存档",
		"MatchMeText":         "我来玩",
		"MatchPartnerText":    "{name} 来玩",
		"MatchChooseText":     "谁来玩？按 ESC 选择（{n} 秒）",
		"MatchWaitText":       "等待 {name} 到达",
		"MatchPickedText":     "已选择 - 等待 {name}（{n} 秒）",
		"MatchWatchDuelText":  "{name} 正在决斗 - 你在观看",
		"MatchWatchQuidText":  "{name} 正在打魁地奇 - 你在观看",
		"MatchWatchFlyText":   "{name} 正在驾驶飞车 - 你在观看",
		"MsgMatchYou":         "你来玩 - 祝你好运！",
		"MsgQuidLeft":         "{name} 已离开 - 正在读取上一个存档",
		"MsgVersion":          "你的搭档使用的 HP2 Coop 版本不同 - 双方需要相同的版本",
		"RejoinWaitText":      "{name} 断开了连接。要等待对方重新加入，还是独自继续？（独自继续：ESC 菜单）",
		"RejoinReconnectText": "与 {name} 的连接中断 - 正在重新建立……（独自继续：ESC 菜单）",
		"AloneButtonText":     "独自继续",
		"AloneTipText":        "不再等待 {name}：对方将无法再加入这局游戏",
		"MsgPlayingAlone":     "你在独自继续游玩",
		"CutAloneText":        "只有你在观看这段过场动画 - 可直接跳过，无需投票",
		"CutSeenText":         "{name} 已经看过这段过场动画 - 可直接跳过，无需投票",
		"RejoinBackText":      "{name} 回来了，正在重新加入 - 游戏马上继续",
		"PauseHintText":       "双方暂停中（{n} 秒）- 继续：按 Esc",
		"FirstJoinText":       "正在等待 {name} - {name} 加入后游戏即开始",
		"MsgRejoinReload":     "双方游戏都将读取最近的共同存档，让你们的世界保持一致",
	},
}

// oneLine keeps a value on its own line, so it can never start a new key or
// a "[section]" in the localization file.
var oneLine = strings.NewReplacer("\r", " ", "\n", " ")

// gameTextIni returns the "Key=Value" lines for lang (English for missing
// languages or keys).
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
		b.WriteString(k + "=" + oneLine.Replace(v) + "\r\n")
	}
	return b.String()
}

// gameTextMarker is the first line of every localization file the launcher
// writes. A file without it belongs to the game or someone else and is
// never overwritten. (A comment line without "=", ignored by the engine.)
const gameTextMarker = "; HP2 Coop texts - written by the HP2 Coop Launcher"

// gameTextPkg is the name of the mod's own localization files
// (HP2Coop.int, HP2Coop.ger, ...), read by the mod with Localize(). The
// launcher's settings file is HP2Coop.ini, a different extension.
const gameTextPkg = "HP2Coop"

// gameTextFile is the content of HP2Coop.<ext> with the texts for lang.
func gameTextFile(lang string) string {
	return gameTextMarker + "\r\n[CoopManager]\r\n" + gameTextIni(lang) + keyPageIni(lang)
}

// keyPageIni: the names of our keys on the game's page of key bindings, which
// looks in section [all] (see keyrows.go). That page draws with the game's own
// fonts: English for the languages whose letters they lack.
func keyPageIni(lang string) string {
	if nativeFont[lang] != "" {
		lang = "en"
	}
	out := "[all]\r\n"
	for _, r := range keyRows {
		out += r.text + "=" + oneLine.Replace(gameTexts[lang][r.text]) + "\r\n"
	}
	return out
}

// writeGameTexts writes the mod's texts in the launcher language lang into
// HP2Coop.<ext> of sysDir, ext being the text language the game runs with,
// and English into HP2Coop.int, the engine's fallback. So the mod follows the
// launcher language even when the game's own text is in another language.
func writeGameTexts(sysDir, ext, lang string) error {
	if !validLangExt(ext) {
		return fmt.Errorf("invalid game language %q", ext)
	}
	files := map[string]string{"int": "en"}
	files[ext] = lang
	var errs []error
	for e, l := range files {
		if e == "ini" {
			continue // that is the settings file
		}
		if err := writeOwnTextFile(filepath.Join(sysDir, gameTextPkg+"."+e), gameTextFile(l)); err != nil {
			errs = append(errs, err)
		}
	}
	removeOldTextFiles(sysDir)
	return errors.Join(errs...)
}

// removeOldTextFiles deletes HGame.<lang> files an earlier launcher version
// wrote (recognised by the marker); the texts now live in HP2Coop.<lang>.
func removeOldTextFiles(sysDir string) {
	old, _ := filepath.Glob(filepath.Join(sysDir, "HGame.*"))
	for _, f := range old {
		if strings.EqualFold(filepath.Ext(f), ".u") {
			continue
		}
		b, err := os.ReadFile(f)
		if err == nil && strings.HasPrefix(gameFileText(b), gameTextMarker) {
			_ = os.Remove(f)
		}
	}
}

// writeOwnTextFile creates path, or overwrites it if the launcher wrote it.
func writeOwnTextFile(path, content string) error {
	old, err := os.ReadFile(path)
	switch {
	case errors.Is(err, fs.ErrNotExist):
	case err != nil:
		return err
	case !strings.HasPrefix(gameFileText(old), gameTextMarker):
		log.Println("not overwriting", path, "- it was not written by the launcher")
		return nil
	}
	return writeGameFile(path, content)
}

// validLangExt: an Unreal language extension such as "int" or "ger"; it is
// part of a file name.
func validLangExt(ext string) bool {
	if ext == "" || len(ext) > 8 {
		return false
	}
	for _, r := range ext {
		if r < 'a' || r > 'z' {
			return false
		}
	}
	return true
}
