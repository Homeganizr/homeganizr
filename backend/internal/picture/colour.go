package picture

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"image"
	"io"
	"math"
	"sync"
)

// The copies have no colour profile, so everyone reads them as sRGB. Two kinds
// of picture say something else with their numbers: a lossy WebP, always, and a
// photo in Display P3, which many phones write. Both are converted. A picture
// with any other profile is read as sRGB, and looks a little off.

// videoRange is what the decoder of a lossy WebP returns: brightness from 16 to
// 235 and colours from 16 to 240, as BT.601 has them, where the image package
// takes both for 0 to 255.
type videoRange struct {
	*image.YCbCr
	// alpha is nil when nothing is transparent.
	alpha  []uint8
	stride int
}

// draw puts rows of the picture on white, from its row top on.
func (v videoRange) draw(strip *image.RGBA, top, rows int) {
	width := v.Rect.Dx()
	for y := range rows {
		line := strip.Pix[y*strip.Stride:][:4*width]
		for x := range width {
			at := image.Pt(v.Rect.Min.X+x, v.Rect.Min.Y+top+y)
			luma, colour := v.YOffset(at.X, at.Y), v.COffset(at.X, at.Y)
			bright := 76309 * (int(v.Y[luma]) - 16) // 255/219, in 65536ths
			blue, red := int(v.Cb[colour])-128, int(v.Cr[colour])-128
			channels := [3]int{bright + 104597*red, bright - 25675*blue - 53279*red, bright + 132201*blue}
			opaque := 255
			if v.alpha != nil {
				opaque = int(v.alpha[(top+y)*v.stride+x])
			}
			for c, value := range channels {
				value = min(max((value+1<<15)>>16, 0), 255)
				line[4*x+c] = uint8((value*opaque + 255*(255-opaque) + 127) / 255)
			}
			line[4*x+3] = 0xff
		}
	}
}

// p3Primaries are the red, green and blue of Display P3 as a profile gives
// them, and sRGBCurve what its brightness follows.
var (
	p3Primaries = [3][3]float64{{0.5151, 0.2412, -0.0011}, {0.2920, 0.6922, 0.0419}, {0.1571, 0.0666, 0.7841}}
	sRGBCurve   = [5]float64{2.4, 1 / 1.055, 0.055 / 1.055, 1 / 12.92, 0.04045}
)

// isDisplayP3 reads a colour profile. One it cannot read is not Display P3.
func isDisplayP3(profile []byte) bool {
	if len(profile) < 132 || string(profile[16:24]) != "RGB XYZ " {
		return false
	}
	for i, primary := range p3Primaries {
		colour := "rgb"[i : i+1]
		// The curve is written with five numbers, or with those and two zeros.
		curve := holds(profile, colour+"TRC", "para\x00\x00\x00\x00\x00\x03\x00\x00", sRGBCurve[:]) ||
			holds(profile, colour+"TRC", "para\x00\x00\x00\x00\x00\x04\x00\x00", append(sRGBCurve[:], 0, 0))
		if !curve || !holds(profile, colour+"XYZ", "XYZ \x00\x00\x00\x00", primary[:]) {
			return false
		}
	}
	return true
}

// holds says whether a part of the profile starts that way and then has those
// numbers, but for rounding.
func holds(profile []byte, name, start string, want []float64) bool {
	const tolerance = 0.002
	parts := profile[132:]
	for range min(binary.BigEndian.Uint32(profile[128:]), 100) {
		if len(parts) < 12 {
			return false
		}
		if string(parts[:4]) != name {
			parts = parts[12:]
			continue
		}
		at := uint64(binary.BigEndian.Uint32(parts[4:]))
		if at > uint64(len(profile)) {
			return false
		}
		numbers, ok := bytes.CutPrefix(profile[at:], []byte(start))
		if !ok || len(numbers) < 4*len(want) {
			return false
		}
		for i, value := range want {
			got := float64(int32(binary.BigEndian.Uint32(numbers[4*i:]))) / 65536 //nolint:gosec // a signed number, by the format
			if math.Abs(got-value) > tolerance {
				return false
			}
		}
		return true
	}
	return false
}

// unpackProfile reads the profile of a PNG: its name, a zero, the zero that says
// how it is packed, and the packed profile.
func unpackProfile(chunk []byte) []byte {
	const most = 64 << 10 // one of Display P3 has some 500 bytes
	_, packed, ok := bytes.Cut(chunk, []byte{0})
	if !ok || len(packed) == 0 {
		return nil
	}
	from, err := zlib.NewReader(bytes.NewReader(packed[1:]))
	if err != nil {
		return nil
	}
	profile, err := io.ReadAll(io.LimitReader(from, most))
	if err != nil {
		return nil
	}
	return profile
}

// curves are the two directions of sRGBCurve: from a byte to light, and from
// light in 4096 steps to a byte.
var curves = sync.OnceValue(func() (c struct {
	light [256]float64
	bytes [4097]uint8
}) {
	for i := range c.light {
		v := float64(i) / 255
		if v <= 0.04045 {
			c.light[i] = v / 12.92
		} else {
			c.light[i] = math.Pow((v+0.055)/1.055, 2.4)
		}
	}
	for i := range c.bytes {
		v := float64(i) / 4096
		if v <= 0.0031308 {
			v *= 12.92
		} else {
			v = 1.055*math.Pow(v, 1/2.4) - 0.055
		}
		c.bytes[i] = uint8(math.Round(255 * v))
	}
	return c
})

// p3ToSRGB turns light in Display P3 into light in sRGB. White stays white.
var p3ToSRGB = [3][3]float64{
	{1.2249402, -0.2249402, 0},
	{-0.0420570, 1.0420570, 0},
	{-0.0196376, -0.0786361, 1.0982737},
}

// toSRGB converts a copy from Display P3. A colour sRGB does not have becomes
// the nearest one, channel by channel.
func toSRGB(pixels *image.RGBA) {
	c := curves()
	for i := 0; i+3 < len(pixels.Pix); i += 4 {
		pixel := pixels.Pix[i : i+3]
		red, green, blue := c.light[pixel[0]], c.light[pixel[1]], c.light[pixel[2]]
		for channel, from := range p3ToSRGB {
			light := from[0]*red + from[1]*green + from[2]*blue
			pixel[channel] = c.bytes[int(min(max(light, 0), 1)*4096+0.5)]
		}
	}
}
