package main

// The maintainer's release key file. It holds the Ed25519 seed that signs
// releases, encrypted with a password: whoever copies the file still cannot
// sign without the password. The password comes from the environment
// variable keyPasswordEnv (release.ps1 asks for it), never from the command
// line, where other programs could read it.

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"strings"
	"unicode/utf8"

	"golang.org/x/crypto/argon2"
)

const (
	keyFileMagic   = "hp2coop-release-key-v1 argon2id"
	keyPasswordEnv = "HP2COOP_KEY_PASSWORD"
	minKeyPassword = 20 // characters

	// Argon2id, deliberately slow: about a second and 256 MB per guess.
	kdfTime    = 4
	kdfMemory  = 256 * 1024 // KiB
	kdfThreads = 4
	saltSize   = 16
)

var errPlainKey = errors.New("release.key is not protected by a password yet: run protect-key.bat first")

func keyPassword(minLen int) (string, error) {
	pw := os.Getenv(keyPasswordEnv)
	os.Unsetenv(keyPasswordEnv)
	if pw == "" {
		return "", fmt.Errorf("no password given (%s)", keyPasswordEnv)
	}
	if utf8.RuneCountInString(pw) < minLen {
		return "", fmt.Errorf("the password must have at least %d characters", minLen)
	}
	return pw, nil
}

func keyCipher(pw string, salt []byte) (cipher.AEAD, error) {
	k := argon2.IDKey([]byte(pw), salt, kdfTime, kdfMemory, kdfThreads, 32)
	block, err := aes.NewCipher(k)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

// sealKey encrypts an Ed25519 seed: magic line, then base64(salt|nonce|sealed seed).
func sealKey(seed []byte, pw string) ([]byte, error) {
	salt := make([]byte, saltSize)
	if _, err := rand.Read(salt); err != nil {
		return nil, err
	}
	aead, err := keyCipher(pw, salt)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	blob := append(append(salt, nonce...), aead.Seal(nil, nonce, seed, []byte(keyFileMagic))...)
	return []byte(keyFileMagic + "\n" + base64.StdEncoding.EncodeToString(blob) + "\n"), nil
}

func openKey(data []byte, pw string) ([]byte, error) {
	head, body, ok := bytes.Cut(data, []byte("\n"))
	if !ok || strings.TrimSpace(string(head)) != keyFileMagic {
		return nil, errors.New("not a protected release key file")
	}
	blob, err := base64.StdEncoding.DecodeString(strings.TrimSpace(string(body)))
	if err != nil || len(blob) < saltSize+12 {
		return nil, errors.New("release key file is damaged")
	}
	aead, err := keyCipher(pw, blob[:saltSize])
	if err != nil {
		return nil, err
	}
	n := saltSize + aead.NonceSize()
	seed, err := aead.Open(nil, blob[saltSize:n], blob[n:], []byte(keyFileMagic))
	if err != nil || len(seed) != ed25519.SeedSize {
		return nil, errors.New("wrong password (or the key file is damaged)")
	}
	return seed, nil
}

func plainKeySeed(data []byte) ([]byte, bool) {
	seed, err := base64.StdEncoding.DecodeString(strings.TrimSpace(string(data)))
	return seed, err == nil && len(seed) == ed25519.SeedSize
}

// writeKeyFile replaces path only once the new content is fully on disk.
func writeKeyFile(path string, data []byte) error {
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func genReleaseKey(path string) error {
	if _, err := os.Stat(path); err == nil {
		return fmt.Errorf("%s already exists; a new key would lock out every launcher that has the old one", path)
	}
	pw, err := keyPassword(minKeyPassword)
	if err != nil {
		return err
	}
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return err
	}
	data, err := sealKey(priv.Seed(), pw)
	if err != nil {
		return err
	}
	if err := writeKeyFile(path, data); err != nil {
		return err
	}
	fmt.Println("Key written to", path)
	fmt.Println("Public key (goes into releasePubKey in launcher/update.go):")
	fmt.Println(base64.StdEncoding.EncodeToString(pub))
	return nil
}

// protectReleaseKey encrypts an existing plain key file in place.
func protectReleaseKey(path string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if bytes.HasPrefix(data, []byte(keyFileMagic)) {
		return errors.New("this key file is already protected by a password")
	}
	seed, ok := plainKeySeed(data)
	if !ok {
		return errors.New("not a release key file")
	}
	pw, err := keyPassword(minKeyPassword)
	if err != nil {
		return err
	}
	sealed, err := sealKey(seed, pw)
	if err != nil {
		return err
	}
	if back, err := openKey(sealed, pw); err != nil || !bytes.Equal(back, seed) {
		return errors.New("self-check of the encrypted key failed; nothing changed")
	}
	if err := writeKeyFile(path, sealed); err != nil {
		return err
	}
	fmt.Println("release.key is now protected by your password.")
	return nil
}

// loadReleaseKey opens a protected key file; plain ones are refused.
func loadReleaseKey(path string) (ed25519.PrivateKey, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	if _, plain := plainKeySeed(data); plain {
		return nil, errPlainKey
	}
	pw, err := keyPassword(1)
	if err != nil {
		return nil, err
	}
	seed, err := openKey(data, pw)
	if err != nil {
		return nil, err
	}
	return ed25519.NewKeyFromSeed(seed), nil
}
