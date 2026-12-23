// Package picturetest makes picture files for tests: ones a phone could have
// taken, with everything a phone notes in them, and ones made to harm.
package picturetest

import (
	"bytes"
	_ "embed"
	"encoding/binary"
	"hash/crc32"
	"image"
	"image/color"
	"image/gif"
	"image/jpeg"
	"image/png"
	"testing"
)

// The four corners of Corners, clockwise from the top left.
var (
	Red   = color.RGBA{R: 0xe0, A: 0xff}
	Green = color.RGBA{G: 0xc0, A: 0xff}
	White = color.RGBA{R: 0xff, G: 0xff, B: 0xff, A: 0xff}
	Blue  = color.RGBA{B: 0xe0, A: 0xff}
)

// Secret texts a file from Photo carries in its metadata.
const (
	CameraMake = "PrivateCameraMaker"
	Comment    = "private comment of the owner"
	XMP        = "http://ns.adobe.com/xap/1.0/"
)

//go:embed testdata/lossy.webp
var lossyWebP []byte

//go:embed testdata/lossy-alpha.webp
var lossyAlphaWebP []byte

//go:embed testdata/lossless.webp
var losslessWebP []byte

// LossyWebP is Corners(64, 48) as cwebp writes it.
func LossyWebP() []byte { return bytes.Clone(lossyWebP) }

// LossyAlphaWebP is transparent on its left half and blue on its right one,
// 64 by 48.
func LossyAlphaWebP() []byte { return bytes.Clone(lossyAlphaWebP) }

// LosslessWebP is Corners(64, 48) as cwebp writes it without loss.
func LosslessWebP() []byte { return bytes.Clone(losslessWebP) }

// Corners is a picture whose four quarters have each their colour, so that a
// turn or a mirror shows.
func Corners(width, height int) *image.RGBA {
	img := image.NewRGBA(image.Rect(0, 0, width, height))
	for y := range height {
		for x := range width {
			corner := Red
			switch {
			case x >= width/2 && y < height/2:
				corner = Green
			case x >= width/2:
				corner = White
			case y >= height/2:
				corner = Blue
			}
			img.SetRGBA(x, y, corner)
		}
	}
	return img
}

// JPEG is a plain JPEG file of Corners.
func JPEG(t testing.TB, width, height int) []byte {
	t.Helper()
	return encodeJPEG(t, Corners(width, height))
}

func encodeJPEG(t testing.TB, img image.Image) []byte {
	t.Helper()
	var file bytes.Buffer
	if err := jpeg.Encode(&file, img, &jpeg.Options{Quality: 92}); err != nil {
		t.Fatal(err)
	}
	return file.Bytes()
}

// PNG is a PNG file of an image.
func PNG(t testing.TB, img image.Image) []byte {
	t.Helper()
	var file bytes.Buffer
	if err := png.Encode(&file, img); err != nil {
		t.Fatal(err)
	}
	return file.Bytes()
}

// GIF is a GIF file of one frame.
func GIF(t testing.TB) []byte {
	t.Helper()
	var file bytes.Buffer
	if err := gif.Encode(&file, Corners(16, 16), nil); err != nil {
		t.Fatal(err)
	}
	return file.Bytes()
}

// Photo is a JPEG file of Corners as a phone would write it: with the
// orientation, a place on Earth, the maker of the camera, an XMP packet, a
// colour profile and a comment.
func Photo(t testing.TB, width, height, orientation int) []byte {
	t.Helper()
	file := JPEG(t, width, height)
	var out bytes.Buffer
	out.Write(file[:2])
	segment(&out, 0xe1, append([]byte("Exif\x00\x00"), EXIF(orientation)...))
	segment(&out, 0xe1, []byte(XMP+"\x00<x:xmpmeta>"+CameraMake+"</x:xmpmeta>"))
	segment(&out, 0xe2, []byte("ICC_PROFILE\x00\x01\x01"+CameraMake))
	segment(&out, 0xfe, []byte(Comment))
	out.Write(file[2:])
	return out.Bytes()
}

func segment(out *bytes.Buffer, marker byte, content []byte) {
	out.Write([]byte{0xff, marker})
	_ = binary.Write(out, binary.BigEndian, uint16(len(content)+2))
	out.Write(content)
}

// EXIF is a camera's notes: the orientation, the maker, and a GPS directory
// with 48 degrees 51 minutes north, 2 degrees 21 minutes east.
func EXIF(orientation int) []byte {
	const (
		header, entry = 8, 12
		main          = 2 + 3*entry + 4
		gps           = 2 + 4*entry + 4
	)
	order := binary.LittleEndian
	maker := append([]byte(CameraMake), 0)
	out := order.AppendUint32([]byte("II*\x00"), header)
	add := func(tag, kind uint16, count, value uint32) {
		out = order.AppendUint16(out, tag)
		out = order.AppendUint16(out, kind)
		out = order.AppendUint32(out, count)
		out = order.AppendUint32(out, value)
	}
	data := uint32(header + main + gps)
	out = order.AppendUint16(out, 3)
	add(0x010f, 2, uint32(len(maker)), data) // the maker
	add(0x0112, 3, 1, uint32(orientation))
	add(0x8825, 4, 1, header+main) // where the GPS directory is
	out = order.AppendUint32(out, 0)
	out = order.AppendUint16(out, 4)
	add(1, 2, 2, 'N')
	add(2, 5, 3, data+uint32(len(maker)))
	add(3, 2, 2, 'E')
	add(4, 5, 3, data+uint32(len(maker))+24)
	out = order.AppendUint32(out, 0)
	out = append(out, maker...)
	for _, part := range []uint32{48, 51, 24, 2, 21, 7} {
		out = order.AppendUint32(out, part)
		out = order.AppendUint32(out, 1)
	}
	return out
}

// PNGWithEXIF puts a camera's notes and a text in a PNG file.
func PNGWithEXIF(t testing.TB, img image.Image, orientation int) []byte {
	t.Helper()
	file := PNG(t, img)
	const afterHeader = 8 + 25
	out := bytes.Clone(file[:afterHeader])
	out = pngChunk(out, "eXIf", EXIF(orientation))
	out = pngChunk(out, "tEXt", []byte("Comment\x00"+Comment))
	return append(out, file[afterHeader:]...)
}

func pngChunk(out []byte, name string, content []byte) []byte {
	out = binary.BigEndian.AppendUint32(out, uint32(len(content)))
	named := append([]byte(name), content...)
	out = append(out, named...)
	return binary.BigEndian.AppendUint32(out, crc32.ChecksumIEEE(named))
}

// HugePNG is a PNG file of some tens of bytes that declares a size.
func HugePNG(width, height uint32) []byte {
	info := binary.BigEndian.AppendUint32(nil, width)
	info = binary.BigEndian.AppendUint32(info, height)
	info = append(info, 8, 6, 0, 0, 0)
	out := pngChunk([]byte("\x89PNG\r\n\x1a\n"), "IHDR", info)
	out = pngChunk(out, "IDAT", []byte{0x78, 0x9c, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01})
	return pngChunk(out, "IEND", nil)
}

// Flat says how FlatJPEG draws.
type Flat struct {
	Width, Height int
	// Sampling is the byte of each component: 0x11, 0x21, 0x22, ...
	Sampling    []byte
	Progressive bool
	// Scans is how many times the picture is drawn, once when zero.
	Scans int
	// RGB marks the colours as red, green and blue.
	RGB bool
}

// FlatJPEG is a JPEG file of one plain colour, written with the fewest bits
// there are: one or two for each block of 64 pixels. It is small for its size
// in pixels, which makes it the costliest file to accept for its bytes.
func FlatJPEG(flat Flat) []byte {
	var out bytes.Buffer
	out.Write([]byte{0xff, 0xd8})
	segment(&out, 0xdb, append([]byte{0}, bytes.Repeat([]byte{1}, 64)...))
	if flat.RGB || len(flat.Sampling) == 4 {
		segment(&out, 0xee, []byte{'A', 'd', 'o', 'b', 'e', 0, 100, 0, 0, 0, 0, 0})
	}
	frame := []byte{8}
	frame = binary.BigEndian.AppendUint16(frame, uint16(flat.Height))
	frame = binary.BigEndian.AppendUint16(frame, uint16(flat.Width))
	frame = append(frame, byte(len(flat.Sampling)))
	scan := []byte{byte(len(flat.Sampling))}
	blocksEach, maxH, maxV := 0, 1, 1
	for i, sampling := range flat.Sampling {
		frame = append(frame, byte(i+1), sampling, 0)
		scan = append(scan, byte(i+1), 0)
		h, v := int(sampling>>4), int(sampling&0x0f)
		blocksEach += h * v
		maxH, maxV = max(maxH, h), max(maxV, v)
	}
	marker, last, bits := byte(0xc0), byte(63), 2
	if flat.Progressive {
		marker, last, bits = 0xc2, 0, 1
	}
	segment(&out, marker, frame)
	// One code of one bit in each table: no difference, and end of block.
	oneCode := append([]byte{1}, make([]byte, 16)...)
	segment(&out, 0xc4, append([]byte{0x00}, oneCode...))
	segment(&out, 0xc4, append([]byte{0x10}, oneCode...))
	units := ((flat.Width + 8*maxH - 1) / (8 * maxH)) * ((flat.Height + 8*maxV - 1) / (8 * maxV))
	drawing := make([]byte, (units*blocksEach*bits+7)/8)
	for range max(1, flat.Scans) {
		segment(&out, 0xda, append(bytes.Clone(scan), 0, last, 0))
		out.Write(drawing)
	}
	out.Write([]byte{0xff, 0xd9})
	return out.Bytes()
}

// FlatWebP is a lossless WebP file of some tens of bytes, of one plain colour,
// up to 16384 pixels a side.
func FlatWebP(width, height int) []byte {
	return RIFF(Chunk{"VP8L", flatLossless(width, height)})
}

// EXIFWebP is LosslessWebP with a camera's notes.
func EXIFWebP(orientation int) []byte {
	const hasEXIF = 1 << 3
	content := losslessWebP[20 : 20+binary.LittleEndian.Uint32(losslessWebP[16:])]
	return RIFF(
		Chunk{"VP8X", []byte{hasEXIF, 0, 0, 0, 63, 0, 0, 47, 0, 0}},
		Chunk{"VP8L", content},
		Chunk{"EXIF", EXIF(orientation)},
	)
}

// AnimatedWebP is a WebP file that moves.
func AnimatedWebP() []byte {
	const animated = 1 << 1
	frame := append(make([]byte, 6), 7, 0, 0, 7, 0, 0, 100, 0, 0, 0)
	still := RIFF(Chunk{"VP8L", flatLossless(8, 8)})[12:]
	return RIFF(
		Chunk{"VP8X", []byte{animated, 0, 0, 0, 7, 0, 0, 7, 0, 0}},
		Chunk{"ANIM", make([]byte, 6)},
		Chunk{"ANMF", append(bytes.Clone(frame), still...)},
		Chunk{"ANMF", append(frame, still...)},
	)
}

// Chunk is a part of a WebP file.
type Chunk struct {
	Name    string
	Content []byte
}

// RIFF puts the parts of a WebP file together.
func RIFF(chunks ...Chunk) []byte {
	body := []byte("WEBP")
	for _, chunk := range chunks {
		body = append(body, chunk.Name...)
		body = binary.LittleEndian.AppendUint32(body, uint32(len(chunk.Content)))
		body = append(body, chunk.Content...)
		if len(chunk.Content)%2 == 1 {
			body = append(body, 0)
		}
	}
	return append(binary.LittleEndian.AppendUint32([]byte("RIFF"), uint32(len(body))), body...)
}

func flatLossless(width, height int) []byte {
	out, held, count := []byte{0x2f}, uint64(0), 0
	write := func(value uint64, bits int) {
		held |= value << count
		for count += bits; count >= 8; count -= 8 {
			out = append(out, byte(held))
			held >>= 8
		}
	}
	write(uint64(width-1), 14)
	write(uint64(height-1), 14)
	write(0, 1+3)   // no transparency, version 0
	write(0, 1+1+1) // no transform, no colour cache, one group of codes
	for _, symbol := range []uint64{0x40, 0x80, 0xc0, 0xff, 0} {
		// A code of one symbol, which takes no bit in the drawing.
		write(1, 1)
		write(0, 1)
		write(1, 1)
		write(symbol, 8)
	}
	write(0, 7)
	return out
}
