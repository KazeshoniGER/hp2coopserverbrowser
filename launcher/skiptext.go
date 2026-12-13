package main

// In-game texts for the cutscene skip vote, in the launcher language.
// {name} and {n} are filled in by the mod. Fixed strings only.
var skipVoteTexts = map[string][2]string{
	"en": {"{name} wants to skip the cutscene ({n}/2)", "press Skip to agree"},
	"de": {"{name} m\u00f6chte die Cutscene \u00fcberspringen ({n}/2)", "zum Zustimmen \u00dcberspringen dr\u00fccken"},
	"fr": {"{name} veut passer la cin\u00e9matique ({n}/2)", "appuie sur Passer pour accepter"},
	"es": {"{name} quiere saltar la escena ({n}/2)", "pulsa Saltar para aceptar"},
	"it": {"{name} vuole saltare la scena ({n}/2)", "premi Salta per accettare"},
	"pl": {"{name} chce pomin\u0105\u0107 scenk\u0119 ({n}/2)", "nacisnij Pomin, aby sie zgodzic"},
	"pt": {"{name} quer pular a cena ({n}/2)", "aperte Pular para concordar"},
	"nl": {"{name} wil de tussenscene overslaan ({n}/2)", "druk op Overslaan om akkoord te gaan"},
}

func skipTexts(lang string, i int) string {
	t, ok := skipVoteTexts[lang]
	if !ok {
		t = skipVoteTexts["en"]
	}
	return t[i]
}
