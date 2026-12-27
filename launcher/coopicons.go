package main

import (
	"bytes"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"strings"
)

// Icons of the co-op buttons in the in-game (ESC) menu, drawn here in the
// style of the game's menu icons (gold ring, dark centre), so no image of
// the game is copied. Written to HGame/Textures, imported by #exec lines
// in CoopInGamePage.uc.
var coopIcons = map[string]func(x, y float64) (rgba [4]float64, ok bool){
	"CoopIconUnstuck.png": iconUnstuck,
	"CoopIconFriend.png":  iconFriend,
	"CoopIconAlone.png":   iconAlone,
	"CoopIconLoad.png":    iconLoad,
	"CoopIconSolve.png":   iconSolve,
	"CoopIconSave.png":    iconSave,
}

// Each icon also as <name>Off.png: grey, for a button on cooldown, and as
// <name>Over.png: the symbol larger and brighter, shown while the mouse is
// over the button (the game's own icons have animated ones).
func writeCoopIcons(dir string) error {
	for name, sym := range coopIcons {
		img := drawIcon(sym)
		base := strings.TrimSuffix(name, ".png")
		over := brightened(drawIcon(func(x, y float64) ([4]float64, bool) { return sym(x/1.15, y/1.15) }))
		for file, im := range map[string]*image.NRGBA{base + ".png": img, base + "Off.png": greyed(img), base + "Over.png": over} {
			var buf bytes.Buffer
			if err := png.Encode(&buf, im); err != nil {
				return err
			}
			dst := filepath.Join(dir, file)
			if old, err := os.ReadFile(dst); err == nil && bytes.Equal(old, buf.Bytes()) {
				continue
			}
			if err := writeFileAll(dst, buf.Bytes()); err != nil {
				return err
			}
		}
	}
	return nil
}

func greyed(src *image.NRGBA) *image.NRGBA {
	out := image.NewNRGBA(src.Rect)
	for i := 0; i+3 < len(src.Pix); i += 4 {
		l := (0.3*float64(src.Pix[i]) + 0.59*float64(src.Pix[i+1]) + 0.11*float64(src.Pix[i+2])) * 0.6
		out.Pix[i], out.Pix[i+1], out.Pix[i+2], out.Pix[i+3] = uint8(l), uint8(l), uint8(l), src.Pix[i+3]
	}
	return out
}

func brightened(src *image.NRGBA) *image.NRGBA {
	out := image.NewNRGBA(src.Rect)
	for i := 0; i+3 < len(src.Pix); i += 4 {
		for k := 0; k < 3; k++ {
			out.Pix[i+k] = uint8(math.Min(255, float64(src.Pix[i+k])*1.3+12))
		}
		out.Pix[i+3] = src.Pix[i+3]
	}
	return out
}

// drawIcon renders 64x64 RGBA with 4x4 supersampling. Coordinates of the
// shape functions: centre 0,0, y up, radius of the icon 32.
func drawIcon(sym func(x, y float64) ([4]float64, bool)) *image.NRGBA {
	const size, ss = 64, 4
	img := image.NewNRGBA(image.Rect(0, 0, size, size))
	for py := 0; py < size; py++ {
		for px := 0; px < size; px++ {
			var acc [4]float64 // premultiplied
			for sy := 0; sy < ss; sy++ {
				for sx := 0; sx < ss; sx++ {
					x := float64(px) + (float64(sx)+0.5)/ss - size/2
					y := size/2 - (float64(py) + (float64(sy)+0.5)/ss)
					c := iconBase(x, y)
					if s, ok := sym(x, y); ok && math.Hypot(x, y) < 31 {
						c = s
					}
					for k := 0; k < 3; k++ {
						acc[k] += c[k] * c[3]
					}
					acc[3] += c[3]
				}
			}
			n := float64(ss * ss)
			a := acc[3] / n
			var out color.NRGBA
			if a > 0 {
				out = color.NRGBA{R: uint8(acc[0] / acc[3]), G: uint8(acc[1] / acc[3]), B: uint8(acc[2] / acc[3]), A: uint8(a * 255)}
			}
			img.SetNRGBA(px, py, out)
		}
	}
	return img
}

// Gold ring around a dark, see-through centre, light from the upper left.
func iconBase(x, y float64) [4]float64 {
	d := math.Hypot(x, y)
	switch {
	case d > 28:
		return [4]float64{}
	case d > 27:
		return [4]float64{60, 34, 6, 1}
	case d > 22:
		light := 0.5 + 0.5*(-x+y)/(math.Sqrt2*d)
		bevel := 1 - math.Abs(d-24.5)/2.5*0.4
		f := (0.5 + 0.5*light) * bevel
		return [4]float64{255 * f, 200 * f, 70 * f, 1}
	case d > 21:
		return [4]float64{60, 34, 6, 1}
	default:
		return [4]float64{14, 12, 30, 0.6}
	}
}

// Symbols are gold and raised (lighter at the top), with a dark outline,
// and may reach over the ring like the game's icons.
func gold(y float64) [4]float64 {
	f := 0.62 + 0.38*clampf((y+18)/36, 0, 1)
	return [4]float64{255 * f, 222 * f, 120 * f, 1}
}

var iconOutline = [4]float64{55, 30, 4, 1}

// A circular arrow (back to a safe place).
func iconUnstuck(x, y float64) ([4]float64, bool) {
	const r, w = 14.0, 3.8
	ha := 48 * math.Pi / 180
	cx, cy := r*math.Cos(ha), r*math.Sin(ha)
	nx, ny := math.Cos(ha), math.Sin(ha)
	tx, ty := math.Sin(ha), -math.Cos(ha)
	head := func(g float64) bool {
		return inTri(x, y,
			[2]float64{cx + nx*(9+g), cy + ny*(9+g)},
			[2]float64{cx - nx*(9+g), cy - ny*(9+g)},
			[2]float64{cx + tx*(11+g*1.5), cy + ty*(11+g*1.5)})
	}
	d := math.Hypot(x, y)
	a := math.Atan2(y, x) * 180 / math.Pi
	if a < 0 {
		a += 360
	}
	arc := func(g float64) bool { return math.Abs(d-r) < w+g && a > 60-g*3 }
	if head(0) || arc(0) {
		return gold(y), true
	}
	if head(1.6) || arc(1.4) {
		return iconOutline, true
	}
	return [4]float64{}, false
}

// Two figures side by side (go to your partner).
func iconFriend(x, y float64) ([4]float64, bool) {
	person := func(cx, cy, s, g float64) bool {
		head := math.Hypot(x-cx, y-(cy+8.5*s)) < 5.2*s+g
		body := math.Hypot((x-cx)/(8.5*s+g), (y-(cy-7*s))/(10*s+g)) < 1 && y < cy+1.5*s+g
		return head || body
	}
	if person(6, 0, 1.0, 0) {
		return gold(y), true
	}
	if person(6, 0, 1.0, 1.6) {
		return iconOutline, true
	}
	if person(-7, 2, 0.85, 0) {
		c := gold(y)
		return [4]float64{c[0] * 0.8, c[1] * 0.8, c[2] * 0.8, 1}, true
	}
	if person(-7, 2, 0.85, 1.6) {
		return iconOutline, true
	}
	return [4]float64{}, false
}

// One figure with an arrow ahead (play on alone).
func iconAlone(x, y float64) ([4]float64, bool) {
	person := func(g float64) bool {
		const cx, cy = -6.0, 0.0
		head := math.Hypot(x-cx, y-(cy+8.5)) < 5.2+g
		body := math.Hypot((x-cx)/(8.5+g), (y-(cy-7))/(10+g)) < 1 && y < cy+1.5+g
		return head || body
	}
	arrow := func(g float64) bool {
		return inTri(x, y, [2]float64{6 - g, 9 + g*1.4}, [2]float64{6 - g, -9 - g*1.4}, [2]float64{17 + g*1.6, 0})
	}
	if person(0) || arrow(0) {
		return gold(y), true
	}
	if person(1.6) || arrow(1.6) {
		return iconOutline, true
	}
	return [4]float64{}, false
}

// An open book, like the game's save books (back to the last save).
func iconLoad(x, y float64) ([4]float64, bool) {
	// two pages meeting at a spine, the outer edges a little higher
	page := func(side, g float64) bool {
		px := x * side
		if px < -g || px > 16+g {
			return false
		}
		top := 9 + px*0.25 + g
		bottom := -11 + px*0.25 - g
		return y < top && y > bottom
	}
	lines := func() bool {
		px := math.Abs(x)
		if px < 3.5 || px > 13 {
			return false
		}
		for _, l := range []float64{4, -1, -6} {
			if math.Abs(y-(l+px*0.25)) < 0.9 {
				return true
			}
		}
		return false
	}
	if lines() && (page(1, 0) || page(-1, 0)) {
		return iconOutline, true
	}
	if math.Abs(x) < 0.9 && y < 9 && y > -11 {
		return iconOutline, true
	}
	if page(1, 0) {
		return gold(y), true
	}
	if page(-1, 0) {
		c := gold(y)
		return [4]float64{c[0] * 0.85, c[1] * 0.85, c[2] * 0.85, 1}, true
	}
	if page(1, 1.6) || page(-1, 1.6) {
		return iconOutline, true
	}
	return [4]float64{}, false
}

// A tick (finish the nearest task).
func iconSolve(x, y float64) ([4]float64, bool) {
	near := func(ax, ay, bx, by, w float64) bool {
		dx, dy := bx-ax, by-ay
		t := math.Max(0, math.Min(1, ((x-ax)*dx+(y-ay)*dy)/(dx*dx+dy*dy)))
		return math.Hypot(x-ax-t*dx, y-ay-t*dy) < w
	}
	tick := func(w float64) bool { return near(-11, 0, -4, -8, w) || near(-4, -8, 12, 10, w) }
	if tick(3) {
		return gold(y), true
	}
	return iconOutline, tick(4.6)
}

// A disk with its label and shutter (quick save).
func iconSave(x, y float64) ([4]float64, bool) {
	box := func(g float64) bool {
		return math.Abs(x) < 12+g && math.Abs(y) < 12+g && x+y < 19+g
	}
	if !box(1.6) {
		return [4]float64{}, false
	}
	shutter := math.Abs(x) < 6 && y > 4
	label := math.Abs(x) < 8 && y < -1 && y > -10
	hole := x > 1.5 && x < 4 && y > 6 && y < 11
	if !box(0) || hole || (label && math.Abs(y+5.5) < 0.9) {
		return iconOutline, true
	}
	c := gold(y)
	if shutter || label {
		return [4]float64{math.Min(1, c[0]*1.25), math.Min(1, c[1]*1.25), math.Min(1, c[2]*1.6), 1}, true
	}
	return [4]float64{c[0] * 0.8, c[1] * 0.8, c[2] * 0.8, 1}, true
}

func inTri(x, y float64, a, b, c [2]float64) bool {
	s := func(p, q [2]float64) float64 { return (x-q[0])*(p[1]-q[1]) - (p[0]-q[0])*(y-q[1]) }
	d1, d2, d3 := s(a, b), s(b, c), s(c, a)
	neg := d1 < 0 || d2 < 0 || d3 < 0
	pos := d1 > 0 || d2 > 0 || d3 > 0
	return !(neg && pos)
}
