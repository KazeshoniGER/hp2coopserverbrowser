package main

import (
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const testPw = "ein sehr langes Test-Passwort mit Ümlauten"

func TestProtectReleaseKey(t *testing.T) {
	_, priv, _ := ed25519.GenerateKey(rand.Reader)
	path := filepath.Join(t.TempDir(), "release.key")
	plain := []byte(base64.StdEncoding.EncodeToString(priv.Seed()) + "\n")
	os.WriteFile(path, plain, 0o600)

	// A plain key is never used for signing.
	t.Setenv(keyPasswordEnv, testPw)
	if _, err := loadReleaseKey(path); !errors.Is(err, errPlainKey) {
		t.Fatalf("plain key: %v", err)
	}
	// Too short a password is refused, the file stays as it was.
	t.Setenv(keyPasswordEnv, "kurz")
	if err := protectReleaseKey(path); err == nil {
		t.Fatal("short password accepted")
	}
	if b, _ := os.ReadFile(path); !bytes.Equal(b, plain) {
		t.Fatal("file changed after a refused password")
	}

	t.Setenv(keyPasswordEnv, testPw)
	if err := protectReleaseKey(path); err != nil {
		t.Fatal(err)
	}
	if os.Getenv(keyPasswordEnv) != "" {
		t.Fatal("password left in the environment")
	}
	sealed, _ := os.ReadFile(path)
	if bytes.Contains(sealed, []byte(strings.TrimSpace(string(plain)))) {
		t.Fatal("seed readable in the protected file")
	}
	t.Setenv(keyPasswordEnv, testPw)
	if err := protectReleaseKey(path); err == nil {
		t.Fatal("protected twice")
	}

	t.Setenv(keyPasswordEnv, testPw)
	got, err := loadReleaseKey(path)
	if err != nil || !got.Equal(priv) {
		t.Fatalf("right password: %v", err)
	}
	t.Setenv(keyPasswordEnv, testPw+"x")
	if _, err := loadReleaseKey(path); err == nil {
		t.Fatal("wrong password accepted")
	}
	t.Setenv(keyPasswordEnv, "")
	if _, err := loadReleaseKey(path); err == nil {
		t.Fatal("no password accepted")
	}

	// A changed byte in the file is noticed.
	lines := strings.SplitN(string(sealed), "\n", 2)
	blob, _ := base64.StdEncoding.DecodeString(strings.TrimSpace(lines[1]))
	blob[len(blob)-1] ^= 1
	if _, err := openKey([]byte(lines[0]+"\n"+base64.StdEncoding.EncodeToString(blob)), testPw); err == nil {
		t.Fatal("tampered file accepted")
	}
}
