package main

import (
	"context"
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

// One-click updates, signed.
//
// A release is two files attached to a GitHub release of this repository:
// HP2Coop-<version>.exe and latest.json. latest.json names the version,
// the exe file, its size and SHA-256, and carries an Ed25519 signature
// over exactly those bytes. The launcher holds only the public key
// (releasePubKey); the private key is a file on the maintainer's PC
// (release.key, never in the repository). So whoever can change the
// releases - a stolen GitHub login included - still cannot make a
// launcher install anything: without the key file the signature does not
// match, and the launcher refuses. A release can also never go back to an
// older version (the signed version must be newer than ours).

// updateBase: where releases are: the newest GitHub release of
// KazeshoniGER/hp2coopserverbrowser (GitHub redirects to the files). A var only so a
// test build can point it at a local server; the signature check stays the
// same either way, so where the files are hosted does not matter for safety.
var updateBase = "https://github.com/KazeshoniGER/hp2coopserverbrowser/releases/latest/download/"

const (
	updateIndex   = "latest.json"
	releaseKind   = "hp2coop-launcher" // signed with the data, so a signature can't be reused for something else
	maxIndexBytes = 16 << 10
	maxExeBytes   = 128 << 20
)

// releasePubKey: the public half of release.key (base64). Empty = updates
// off (a build before the first key was made).
const releasePubKey = "GdrUeEsvGbX6I23tkOa8JK0ZwAVdhAks0VnvE4qc0P0="

var errTooLarge = errors.New("too large")

type releaseInfo struct {
	Kind    string `json:"kind"`
	Version string `json:"version"`
	File    string `json:"file"`
	Size    int64  `json:"size"`
	SHA256  string `json:"sha256"`
}

type signedIndex struct {
	Info string `json:"info"` // the signed JSON, kept as text so no reformatting can change it
	Sig  string `json:"sig"`
}

var releaseFileRe = regexp.MustCompile(`^HP2Coop-[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}\.exe$`)

// parseVersion: "1.2.3" -> [1 2 3]; anything else (a "dev" build) counts
// as 0.0.0, so it is offered every release.
func parseVersion(v string) [3]int {
	var out [3]int
	parts := strings.Split(strings.TrimPrefix(strings.TrimSpace(v), "v"), ".")
	if len(parts) != 3 {
		return out
	}
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil || n < 0 {
			return [3]int{}
		}
		out[i] = n
	}
	return out
}

func newerVersion(a, b string) bool { // a > b
	x, y := parseVersion(a), parseVersion(b)
	for i := range x {
		if x[i] != y[i] {
			return x[i] > y[i]
		}
	}
	return false
}

// verifyIndex checks the signature and the contents of latest.json.
func verifyIndex(data []byte, pub ed25519.PublicKey) (*releaseInfo, error) {
	var idx signedIndex
	if err := json.Unmarshal(data, &idx); err != nil {
		return nil, fmt.Errorf("index: %w", err)
	}
	sig, err := base64.StdEncoding.DecodeString(idx.Sig)
	if err != nil || len(sig) != ed25519.SignatureSize {
		return nil, errors.New("index: bad signature")
	}
	if len(pub) != ed25519.PublicKeySize || !ed25519.Verify(pub, []byte(idx.Info), sig) {
		return nil, errors.New("index: signature does not match")
	}
	var info releaseInfo
	if err := json.Unmarshal([]byte(idx.Info), &info); err != nil {
		return nil, fmt.Errorf("index info: %w", err)
	}
	if info.Kind != releaseKind || !releaseFileRe.MatchString(info.File) ||
		info.File != "HP2Coop-"+info.Version+".exe" ||
		info.Size <= 0 || info.Size > maxExeBytes || len(info.SHA256) != 64 {
		return nil, errors.New("index: unexpected contents")
	}
	if _, err := hex.DecodeString(info.SHA256); err != nil {
		return nil, errors.New("index: bad checksum")
	}
	return &info, nil
}

func releaseKey() ed25519.PublicKey {
	b, err := base64.StdEncoding.DecodeString(releasePubKey)
	if err != nil || len(b) != ed25519.PublicKeySize {
		return nil
	}
	return ed25519.PublicKey(b)
}

// ---------- state for the UI ----------

type UpdateState struct {
	Enabled    bool   `json:"enabled"`  // this build can update itself
	Checking   bool   `json:"checking"` // asking GitHub
	Installing bool   `json:"installing"`
	Latest     string `json:"latest,omitempty"` // newest signed version found
	Available  bool   `json:"available"`        // newer than ours
	Error      *Msg   `json:"error,omitempty"`
	Checked    int64  `json:"checked,omitempty"` // unix time of the last answer
	// The version this launcher replaced, for "updated to …" right after an update.
	UpdatedFrom string `json:"updatedFrom,omitempty"`
}

type updater struct {
	mu   sync.Mutex
	st   UpdateState
	info *releaseInfo
	http *http.Client
	base string
	key  ed25519.PublicKey // nil: updates off
}

var updates = &updater{
	http: &http.Client{}, // (no limit on the whole: get gives up when nothing comes any more)
	base: updateBase,
	key:  releaseKey(),
}

func (u *updater) State() UpdateState {
	u.mu.Lock()
	defer u.mu.Unlock()
	s := u.st
	s.Enabled = u.key != nil
	return s
}

// stallTime: a download that brings nothing for so long is given up.
const stallTime = 30 * time.Second

// aliveReader puts the end off with everything that arrives.
type aliveReader struct {
	r io.Reader
	t *time.Timer
}

func (a aliveReader) Read(p []byte) (int, error) {
	n, err := a.r.Read(p)
	if n > 0 {
		a.t.Reset(stallTime)
	}
	return n, err
}

func (u *updater) get(ctx context.Context, url string, limit int64) ([]byte, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	alive := time.AfterFunc(stallTime, cancel)
	defer alive.Stop()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "HP2CoopLauncher/"+version)
	res, err := u.http.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("HTTP %d", res.StatusCode)
	}
	data, err := io.ReadAll(io.LimitReader(aliveReader{res.Body, alive}, limit+1))
	if err != nil {
		return nil, err
	}
	if int64(len(data)) > limit {
		return nil, errTooLarge
	}
	return data, nil
}

// SetUpdatedFrom takes the version the updater passed to the new launcher;
// anything that is not an older x.y.z is ignored.
func (u *updater) SetUpdatedFrom(old string) {
	if parseVersion(old) == [3]int{} || !newerVersion(version, old) {
		return
	}
	u.mu.Lock()
	u.st.UpdatedFrom = old
	u.mu.Unlock()
}

// restartArgs are our own arguments for the new launcher, with
// -updated-from set to the version it replaces.
func restartArgs(args []string, from string) []string {
	out := make([]string, 0, len(args)+2)
	for i := 0; i < len(args); i++ {
		a := strings.TrimLeft(args[i], "-")
		if a == "updated-from" {
			i++ // its value
			continue
		}
		if strings.HasPrefix(a, "updated-from=") {
			continue
		}
		out = append(out, args[i])
	}
	return append(out, "-updated-from", from)
}

// Check asks for latest.json. Quiet: a launcher without internet or
// without a release just shows nothing.
func (u *updater) Check(ctx context.Context) {
	pub := u.key
	if pub == nil {
		return
	}
	u.mu.Lock()
	if u.st.Checking || u.st.Installing {
		u.mu.Unlock()
		return
	}
	u.st.Checking = true
	u.st.Error = nil
	u.mu.Unlock()

	cctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	data, err := u.get(cctx, u.base+updateIndex, maxIndexBytes)
	var info *releaseInfo
	if err == nil {
		info, err = verifyIndex(data, pub)
	}

	u.mu.Lock()
	defer u.mu.Unlock()
	u.st.Checking = false
	u.st.Checked = time.Now().Unix()
	if err != nil {
		log.Printf("update check: %v", err)
		u.st.Error = M("update.checkFailed")
		return
	}
	u.info = info
	u.st.Latest = info.Version
	u.st.Available = newerVersion(info.Version, version)
	log.Printf("update check: latest %s, we are %s", info.Version, version)
}

// Install downloads the release, checks it against the signed checksum,
// puts it in place of our own exe and starts it. The caller quits. mayI is
// asked once more after the download (which can take a while).
func (u *updater) Install(ctx context.Context, args []string, mayI func() error) error {
	u.mu.Lock()
	info := u.info
	if info == nil || !u.st.Available {
		u.mu.Unlock()
		return E("update.none")
	}
	if u.st.Installing {
		u.mu.Unlock()
		return E("update.busy")
	}
	u.st.Installing = true
	u.st.Error = nil
	u.mu.Unlock()

	err := u.install(ctx, info, args, mayI)
	u.mu.Lock()
	u.st.Installing = false
	if err != nil {
		u.st.Error = asMsg(err)
	}
	u.mu.Unlock()
	return err
}

func (u *updater) install(ctx context.Context, info *releaseInfo, args []string, mayI func() error) error {
	self, err := os.Executable()
	if err != nil {
		return E("update.failed", "detail", err.Error())
	}
	if s, err := filepath.EvalSymlinks(self); err == nil {
		self = s
	}
	data, err := u.get(ctx, u.base+info.File, info.Size)
	if errors.Is(err, errTooLarge) {
		log.Printf("update: download is larger than the signed size")
		return E("update.badFile")
	}
	if err != nil {
		log.Printf("update download: %v", err)
		return E("update.failed", "detail", err.Error())
	}
	sum := sha256.Sum256(data)
	if int64(len(data)) != info.Size || hex.EncodeToString(sum[:]) != strings.ToLower(info.SHA256) {
		log.Printf("update: download does not match the signed checksum")
		return E("update.badFile")
	}
	if err := mayI(); err != nil {
		return err
	}
	newPath, oldPath := self+".new", self+".old"
	_ = os.Remove(newPath)
	if err := os.WriteFile(newPath, data, 0o755); err != nil {
		return E("update.noWrite", "dir", filepath.Dir(self))
	}
	_ = os.Remove(oldPath)
	// A running exe can be renamed on Windows, not overwritten.
	if err := os.Rename(self, oldPath); err != nil {
		_ = os.Remove(newPath)
		return E("update.noWrite", "dir", filepath.Dir(self))
	}
	if err := os.Rename(newPath, self); err != nil {
		_ = os.Rename(oldPath, self) // put ours back
		return E("update.noWrite", "dir", filepath.Dir(self))
	}
	cmd := exec.Command(self, args...)
	cmd.Dir = filepath.Dir(self)
	if err := cmd.Start(); err != nil {
		_ = os.Rename(self, newPath)
		_ = os.Rename(oldPath, self)
		return E("update.failed", "detail", err.Error())
	}
	log.Printf("update: %s installed, restarting", info.Version)
	return nil
}

// cleanupOldExe removes what an update left: our previous exe.
func cleanupOldExe() {
	self, err := os.Executable()
	if err != nil {
		return
	}
	for i := 0; i < 10; i++ { // the old process may still be closing
		if err := os.Remove(self + ".old"); err == nil || os.IsNotExist(err) {
			break
		}
		time.Sleep(500 * time.Millisecond)
	}
	_ = os.Remove(self + ".new")
}

// ---------- maintainer side: key and signing ----------

// genReleaseKey writes a new private key file and prints the public key
// to put into releasePubKey. It never overwrites an existing key.
// signRelease writes latest.json for exe next to it.
func signRelease(keyPath, exe, ver, out string) error {
	priv, err := loadReleaseKey(keyPath)
	if err != nil {
		return err
	}
	if pub := releaseKey(); pub == nil || !pub.Equal(priv.Public()) {
		return errors.New("this key does not belong to releasePubKey in launcher/update.go")
	}
	if parseVersion(ver) == ([3]int{}) {
		return fmt.Errorf("version %q is not x.y.z", ver)
	}
	data, err := os.ReadFile(exe)
	if err != nil {
		return err
	}
	sum := sha256.Sum256(data)
	info, _ := json.Marshal(releaseInfo{
		Kind: releaseKind, Version: ver, File: "HP2Coop-" + ver + ".exe",
		Size: int64(len(data)), SHA256: hex.EncodeToString(sum[:]),
	})
	idx, _ := json.MarshalIndent(signedIndex{
		Info: string(info), Sig: base64.StdEncoding.EncodeToString(ed25519.Sign(priv, info)),
	}, "", "  ")
	if _, err := verifyIndex(idx, releaseKey()); err != nil {
		return err
	}
	return os.WriteFile(out, append(idx, '\n'), 0o644)
}
