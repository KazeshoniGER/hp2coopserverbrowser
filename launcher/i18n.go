package main

import (
	"errors"
	"io/fs"
	"strings"
)

// Msg is a translatable UI message. The launcher only sends keys and
// arguments; the UI (web/i18n.js) turns them into text in the chosen
// language.
type Msg struct {
	Key  string            `json:"key"`
	Args map[string]string `json:"args,omitempty"`
}

// M builds a message from a key and key/value argument pairs.
func M(key string, kv ...string) *Msg {
	m := &Msg{Key: key}
	if len(kv) > 1 {
		m.Args = map[string]string{}
		for i := 0; i+1 < len(kv); i += 2 {
			m.Args[kv[i]] = kv[i+1]
		}
	}
	return m
}

// UIError is an error that carries a translatable message.
type UIError struct{ *Msg }

func (e UIError) Error() string {
	if e.Args == nil {
		return e.Key
	}
	var b strings.Builder
	b.WriteString(e.Key)
	for k, v := range e.Args {
		b.WriteString(" " + k + "=" + v)
	}
	return b.String()
}

// E builds a translatable error.
func E(key string, kv ...string) error { return UIError{M(key, kv...)} }

// asMsg converts any error into a message for the UI.
func asMsg(err error) *Msg {
	if ue, ok := err.(UIError); ok {
		return ue.Msg
	}
	if errors.Is(err, fs.ErrPermission) {
		return M("err.noAccess")
	}
	return M("err.generic", "detail", err.Error())
}

// Reject reasons sent between launchers. Only these values are accepted, so a
// remote player cannot inject arbitrary text keys.
var rejectReasons = map[string]bool{"full": true, "badPassword": true, "hostError": true, "kicked": true}

var languages = map[string]bool{"en": true, "de": true, "fr": true, "es": true, "it": true, "pl": true, "pt": true, "nl": true, "zh": true}
