//go:build ignore

// Writes version_windows_amd64.syso: the name, version and description Windows
// shows under Properties > Details. "go build" links the file by itself.
// Used by build.ps1: go run versioninfo.go 1.2.3
package main

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"os"
	"unicode/utf16"
)

const outFile = "version_windows_amd64.syso"

func u16(s string) []byte {
	var b bytes.Buffer
	binary.Write(&b, binary.LittleEndian, append(utf16.Encode([]rune(s)), 0))
	return b.Bytes()
}

func pad4(b []byte) []byte {
	for len(b)%4 != 0 {
		b = append(b, 0)
	}
	return b
}

// node is one block of a VERSIONINFO resource: length, value length, type
// (1 = text), key, value, children, each part starting at a multiple of four.
func node(key string, text bool, value []byte, children ...[]byte) []byte {
	valueLen, kind := len(value), uint16(0)
	if text {
		valueLen, kind = len(value)/2, 1
	}
	b := make([]byte, 6)
	b = pad4(append(b, u16(key)...))
	b = append(b, value...)
	for _, c := range children {
		b = append(pad4(b), c...)
	}
	binary.LittleEndian.PutUint16(b[0:], uint16(len(b)))
	binary.LittleEndian.PutUint16(b[2:], uint16(valueLen))
	binary.LittleEndian.PutUint16(b[4:], kind)
	return b
}

func versionInfo(version string) []byte {
	var major, minor, patch uint32
	fmt.Sscanf(version, "%d.%d.%d", &major, &minor, &patch) // "dev" stays 0.0.0
	var fixed bytes.Buffer
	binary.Write(&fixed, binary.LittleEndian, []uint32{
		0xFEEF04BD, 0x00010000, // signature, structure version
		major<<16 | minor, patch << 16, // file version
		major<<16 | minor, patch << 16, // product version
		0x3F, 0, // flags
		0x00040004, 1, 0, // for Windows NT, a program
		0, 0, // date
	})
	var texts [][]byte
	for _, t := range [][2]string{
		{"CompanyName", "HP2 Co-op (open source fan project)"},
		{"FileDescription", "HP2 Co-op Launcher"},
		{"FileVersion", version},
		{"InternalName", "HP2Coop"},
		{"OriginalFilename", "HP2Coop.exe"},
		{"ProductName", "HP2 Co-op Launcher"},
		{"ProductVersion", version},
		{"Comments", "https://github.com/KazeshoniGER/hp2coopserverbrowser"},
	} {
		texts = append(texts, node(t[0], true, u16(t[1])))
	}
	return node("VS_VERSION_INFO", false, fixed.Bytes(),
		node("StringFileInfo", true, nil, node("040904B0", true, nil, texts...)),
		node("VarFileInfo", true, nil, node("Translation", false, []byte{0x09, 0x04, 0xB0, 0x04})))
}

// object wraps the resource in a COFF object file with one .rsrc section.
func object(res []byte) []byte {
	const rsrcVersion, english = 16, 0x409
	le := binary.LittleEndian
	var s bytes.Buffer
	// three directory levels: type, id, language; then the data entry
	for i, id := range []uint32{rsrcVersion, 1, english} {
		next := uint32((i + 1) * 24)
		if i < 2 {
			next |= 0x80000000 // another directory
		}
		binary.Write(&s, le, []uint32{0, 0, 0, 1 << 16, id, next})
	}
	const entry = 3 * 24
	binary.Write(&s, le, []uint32{entry + 16, uint32(len(res)), 0, 0})
	s.Write(pad4(res))

	const header = 20 + 40
	relocs := uint32(header + s.Len())
	var o bytes.Buffer
	binary.Write(&o, le, []uint16{0x8664, 1}) // amd64, one section
	binary.Write(&o, le, []uint32{0, relocs + 10, 1})
	binary.Write(&o, le, []uint16{0, 0})
	o.WriteString(".rsrc\x00\x00\x00")
	binary.Write(&o, le, []uint32{0, 0, uint32(s.Len()), header, relocs, 0})
	binary.Write(&o, le, []uint16{1, 0})
	binary.Write(&o, le, uint32(0x40000040)) // read-only data
	o.Write(s.Bytes())
	// the data entry holds an address the linker fills in (ADDR32NB)
	binary.Write(&o, le, []uint32{entry, 0})
	binary.Write(&o, le, uint16(3))
	// the symbol of the section, and an empty string table
	o.WriteString(".rsrc\x00\x00\x00")
	binary.Write(&o, le, uint32(0))
	binary.Write(&o, le, []uint16{1, 0})
	o.Write([]byte{3, 0})
	binary.Write(&o, le, uint32(4))
	return o.Bytes()
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: go run versioninfo.go 1.2.3")
		os.Exit(1)
	}
	if err := os.WriteFile(outFile, object(versionInfo(os.Args[1])), 0o644); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
