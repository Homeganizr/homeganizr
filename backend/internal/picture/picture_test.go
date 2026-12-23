package picture_test

import (
	"bytes"
	"context"
	"errors"
	"image"
	"image/color"
	"image/jpeg"
	"runtime"
	"strings"
	"testing"

	"github.com/homeganizr/homeganizr/backend/internal/picture"
	"github.com/homeganizr/homeganizr/backend/internal/picture/picturetest"
)

func process(t *testing.T, file []byte) (picture.Copies, image.Image, image.Image) {
	t.Helper()
	copies, err := picture.Process(t.Context(), file)
	if err != nil {
		t.Fatal(err)
	}
	return copies, read(t, copies.Large), read(t, copies.Small)
}

func read(t *testing.T, file []byte) image.Image {
	t.Helper()
	img, err := jpeg.Decode(bytes.NewReader(file))
	if err != nil {
		t.Fatal(err)
	}
	return img
}

// corners names the colours of the four corners, clockwise from the top left.
func corners(img image.Image) string {
	size := img.Bounds().Size()
	names := ""
	for _, at := range []image.Point{
		{size.X / 4, size.Y / 4}, {3 * size.X / 4, size.Y / 4},
		{3 * size.X / 4, 3 * size.Y / 4}, {size.X / 4, 3 * size.Y / 4},
	} {
		names += name(img.At(at.X, at.Y))
	}
	return names
}

func name(c color.Color) string {
	r, g, b, _ := c.RGBA()
	high := func(v uint32) bool { return v > 0x8000 }
	switch {
	case high(r) && high(g) && high(b):
		return "W"
	case high(r) && !high(g) && !high(b):
		return "R"
	case high(g) && !high(r) && !high(b):
		return "G"
	case high(b) && !high(r) && !high(g):
		return "B"
	}
	return "?"
}

// markers lists the segments of a JPEG file before its drawing.
func markers(t *testing.T, file []byte) []byte {
	t.Helper()
	var found []byte
	for at := 2; at+4 <= len(file); {
		if file[at] != 0xff {
			t.Fatalf("no segment at %d", at)
		}
		found = append(found, file[at+1])
		if file[at+1] == 0xda {
			return found
		}
		at += 2 + int(file[at+2])<<8 + int(file[at+3])
	}
	t.Fatal("no drawing")
	return nil
}

func requireNoMetadata(t *testing.T, file []byte) {
	t.Helper()
	for _, marker := range markers(t, file) {
		if marker >= 0xe0 && marker <= 0xef || marker == 0xfe {
			t.Errorf("a copy has a metadata segment %#x", marker)
		}
	}
	for _, trace := range []string{"Exif", picturetest.CameraMake, picturetest.Comment, picturetest.XMP, "ICC_PROFILE", "II*\x00"} {
		if bytes.Contains(file, []byte(trace)) {
			t.Errorf("a copy contains %q", trace)
		}
	}
}

func TestAPhotoLosesItsMetadataAndIsMadeSmaller(t *testing.T) {
	photo := picturetest.Photo(t, 4000, 3000, 6)
	if !bytes.Contains(photo, []byte(picturetest.CameraMake)) {
		t.Fatal("the photo of the test has no metadata to lose")
	}
	copies, large, small := process(t, photo)
	if got, want := large.Bounds().Size(), image.Pt(1200, 1600); got != want {
		t.Errorf("the large copy is %v, want %v", got, want)
	}
	if copies.Width != 1200 || copies.Height != 1600 {
		t.Errorf("the size said is %dx%d", copies.Width, copies.Height)
	}
	if got, want := small.Bounds().Size(), image.Pt(240, 320); got != want {
		t.Errorf("the small copy is %v, want %v", got, want)
	}
	for _, file := range [][]byte{copies.Large, copies.Small} {
		requireNoMetadata(t, file)
	}
}

// The corners are red, green, white, blue, clockwise from the top left, as
// stored; the camera's note says how to show them.
func TestTheOrientationIsAppliedToThePixels(t *testing.T) {
	for orientation, want := range map[int]string{
		0: "RGWB", 1: "RGWB", 2: "GRBW", 3: "WBRG", 4: "BWGR",
		5: "RBWG", 6: "BRGW", 7: "WGRB", 8: "GWBR", 9: "RGWB",
	} {
		size := image.Pt(80, 40)
		if orientation >= 5 && orientation <= 8 {
			size = image.Pt(40, 80)
		}
		for format, file := range map[string][]byte{
			"jpeg": picturetest.Photo(t, 80, 40, orientation),
			"png":  picturetest.PNGWithEXIF(t, picturetest.Corners(80, 40), orientation),
		} {
			_, large, small := process(t, file)
			if large.Bounds().Size() != size {
				t.Errorf("%s, orientation %d: %v", format, orientation, large.Bounds().Size())
			}
			if got := corners(large); got != want {
				t.Errorf("%s, orientation %d: the large copy is %s, want %s", format, orientation, got, want)
			}
			if got := corners(small); got != want {
				t.Errorf("%s, orientation %d: the small copy is %s, want %s", format, orientation, got, want)
			}
		}
	}
	if _, large, _ := process(t, picturetest.EXIFWebP(6)); corners(large) != "BRGW" || large.Bounds().Dx() != 48 {
		t.Errorf("webp, orientation 6: %s, %v", corners(large), large.Bounds())
	}
}

func TestTheAcceptedFormats(t *testing.T) {
	for name, file := range map[string][]byte{
		"jpeg":          picturetest.JPEG(t, 64, 48),
		"png":           picturetest.PNG(t, picturetest.Corners(64, 48)),
		"lossy webp":    picturetest.LossyWebP(),
		"lossless webp": picturetest.LosslessWebP(),
	} {
		copies, large, _ := process(t, file)
		if got := corners(large); got != "RGWB" {
			t.Errorf("%s: %s", name, got)
		}
		if copies.Width != 64 || copies.Height != 48 {
			t.Errorf("%s: %dx%d: a small picture is not enlarged", name, copies.Width, copies.Height)
		}
	}
}

// requireColour checks one pixel, to within what the JPEG of the copy loses.
func requireColour(t *testing.T, what string, img image.Image, at image.Point, want color.RGBA) {
	t.Helper()
	r, g, b, _ := img.At(at.X, at.Y).RGBA()
	for i, got := range []uint32{r, g, b} {
		if value := int([]uint8{want.R, want.G, want.B}[i]); value-int(got>>8) > 4 || int(got>>8)-value > 4 {
			t.Errorf("%s is (%d, %d, %d), want (%d, %d, %d)", what, r>>8, g>>8, b>>8, want.R, want.G, want.B)
			return
		}
	}
}

// A lossy WebP stores brightness from 16 to 235 and not from 0 to 255.
func TestALossyWebPKeepsItsColours(t *testing.T) {
	_, large, _ := process(t, picturetest.ColoursWebP())
	requireColour(t, "black", large, image.Pt(8, 16), color.RGBA{})
	requireColour(t, "white", large, image.Pt(48, 16), color.RGBA{R: 255, G: 255, B: 255})
	requireColour(t, "red", large, image.Pt(88, 16), color.RGBA{R: 220, G: 30, B: 30})
	_, large, _ = process(t, picturetest.LossyAlphaWebP())
	requireColour(t, "blue, not transparent", large, image.Pt(48, 24), color.RGBA{B: 0xe0})
}

// Phones write Display P3, whose numbers mean other colours than those of sRGB,
// which is what a copy without a profile is read as.
func TestDisplayP3BecomesSRGB(t *testing.T) {
	red, middle := color.RGBA{R: 234, G: 51, B: 35, A: 255}, image.Pt(16, 16)
	for name, build := range map[string]func(testing.TB, color.Color, []byte) []byte{"jpeg": picturetest.JPEGWithProfile, "png": picturetest.PNGWithProfile} {
		for _, test := range []struct{ from, want color.RGBA }{
			{red, color.RGBA{R: 255}},
			{color.RGBA{R: 128, G: 128, B: 128, A: 255}, color.RGBA{R: 128, G: 128, B: 128}},
			{color.RGBA{R: 255, G: 255, B: 255, A: 255}, color.RGBA{R: 255, G: 255, B: 255}},
			{color.RGBA{G: 255, A: 255}, color.RGBA{G: 255}}, // outside sRGB: the nearest
			{color.RGBA{R: 100, G: 150, B: 200, A: 255}, color.RGBA{R: 82, G: 152, B: 204}},
		} {
			_, large, _ := process(t, build(t, test.from, picturetest.DisplayP3()))
			requireColour(t, name, large, middle, test.want)
		}
		_, large, _ := process(t, build(t, red, picturetest.DisplayP3Long()))
		requireColour(t, name+", longer curve", large, middle, color.RGBA{R: 255})
		broken := picturetest.DisplayP3()
		for name, profile := range map[string][]byte{"cut": broken[:200], "none": {}, "junk": bytes.Repeat([]byte{0xff}, 600)} {
			_, large, _ := process(t, build(t, red, profile))
			requireColour(t, name, large, middle, red)
		}
	}
	_, large, _ := process(t, picturetest.WebPWithProfile(picturetest.DisplayP3()))
	requireColour(t, "webp white", large, image.Pt(48, 16), color.RGBA{R: 255, G: 255, B: 255})
	requireColour(t, "webp red", large, image.Pt(88, 16), color.RGBA{R: 241})
}

func TestTransparencyBecomesWhite(t *testing.T) {
	half := image.NewNRGBA(image.Rect(0, 0, 64, 48))
	for y := range 48 {
		for x := 32; x < 64; x++ {
			half.SetNRGBA(x, y, color.NRGBA{B: 0xe0, A: 0xff})
		}
	}
	for name, file := range map[string][]byte{
		"png":  picturetest.PNG(t, half),
		"webp": picturetest.LossyAlphaWebP(),
	} {
		if _, large, _ := process(t, file); corners(large) != "WBBW" {
			t.Errorf("%s: %s", name, corners(large))
		}
	}
}

func TestExtremeProportions(t *testing.T) {
	for _, size := range []image.Point{{1, 1}, {1, 5000}, {5000, 1}, {1601, 1600}, {17, 3}} {
		copies, large, small := process(t, picturetest.PNG(t, image.NewGray(image.Rectangle{Max: size})))
		for _, img := range []image.Image{large, small} {
			got := img.Bounds().Size()
			if got.X < 1 || got.Y < 1 || got.X > min(size.X, picture.LargeSide) || got.Y > min(size.Y, picture.LargeSide) {
				t.Errorf("%v became %v", size, got)
			}
		}
		if copies.Width != large.Bounds().Dx() {
			t.Errorf("%v: said %d wide", size, copies.Width)
		}
	}
}

func TestWhatIsRefused(t *testing.T) {
	photo := picturetest.Photo(t, 400, 300, 1)
	cut := picturetest.PNG(t, picturetest.Corners(64, 48))
	repeated := picturetest.FlatJPEG(picturetest.Flat{Width: 64, Height: 64, Sampling: []byte{0x11}, Scans: 101})
	twice := bytes.Clone(photo[:2])
	twice = append(twice, picturetest.FlatJPEG(picturetest.Flat{Width: 60000, Height: 60000, Sampling: []byte{0x11}})[2:200]...)
	twice = append(twice, photo[2:]...)

	for name, test := range map[string]struct {
		file []byte
		want error
	}{
		"nothing":                      {nil, picture.ErrUnsupported},
		"text":                         {[]byte("hello"), picture.ErrUnsupported},
		"html":                         {[]byte("<!doctype html><script>alert(1)</script>"), picture.ErrUnsupported},
		"svg":                          {[]byte(`<svg xmlns="http://www.w3.org/2000/svg"/>`), picture.ErrUnsupported},
		"gif":                          {picturetest.GIF(t), picture.ErrUnsupported},
		"heic":                         {[]byte("\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic"), picture.ErrUnsupported},
		"a webp that moves":            {picturetest.AnimatedWebP(), picture.ErrUnsupported},
		"a jpeg cut short":             {photo[:len(photo)/2], picture.ErrUnreadable},
		"a jpeg cut in its header":     {photo[:40], picture.ErrUnreadable},
		"a jpeg signature":             {[]byte("\xff\xd8\xff"), picture.ErrUnreadable},
		"a png cut short":              {cut[:len(cut)-30], picture.ErrUnreadable},
		"a webp cut short":             {picturetest.LossyWebP()[:60], picture.ErrUnreadable},
		"html after a jpeg signature":  {[]byte("\xff\xd8\xff<!doctype html><script></script>"), picture.ErrUnreadable},
		"a jpeg with two frames":       {twice, picture.ErrUnreadable},
		"a jpeg of no pixels":          {picturetest.FlatJPEG(picturetest.Flat{Height: 5, Sampling: []byte{0x11}}), picture.ErrUnreadable},
		"a huge png":                   {picturetest.HugePNG(60000, 60000), picture.ErrTooManyPixels},
		"the largest png":              {picturetest.HugePNG(1<<31-1, 1<<31-1), picture.ErrTooManyPixels},
		"a huge jpeg":                  {picturetest.FlatJPEG(picturetest.Flat{Width: 65535, Height: 65535, Sampling: []byte{0x11}})[:400], picture.ErrTooManyPixels},
		"a huge webp":                  {picturetest.FlatWebP(16384, 16384), picture.ErrTooManyPixels},
		"a jpeg drawn again and again": {repeated, picture.ErrUnreadable},
		"a grey jpeg drawn twice":      {picturetest.FlatJPEG(picturetest.Flat{Width: 64, Height: 64, Sampling: []byte{0x11}, Scans: 2}), picture.ErrUnreadable},
		"a jpeg drawn twice":           {picturetest.FlatJPEG(picturetest.Flat{Width: 64, Height: 64, Sampling: []byte{0x11, 0x22, 0x11}, Scans: 2}), picture.ErrUnreadable},
		"too many progressive passes":  {picturetest.FlatJPEG(picturetest.Flat{Width: 64, Height: 64, Sampling: []byte{0x11}, Progressive: true, Scans: 31}), picture.ErrTooManyPixels},
		"a row of 33 million pixels":   {picturetest.WideRow(t, 33_000_000, 1, 16), picture.ErrTooManyPixels},
		"a row of 50 million pixels":   {picturetest.WideRow(t, 50_000_000, 1, 8), picture.ErrTooManyPixels},
		"a column too long":            {picturetest.WideRow(t, 1, 65_536, 8), picture.ErrTooManyPixels},
		"a costly progressive jpeg":    {picturetest.FlatJPEG(picturetest.Flat{Width: 6000, Height: 5000, Sampling: []byte{0x11, 0x11, 0x11}, Progressive: true}), picture.ErrTooManyPixels},
		"a file of too many bytes":     {append(bytes.Clone(photo), make([]byte, picture.MaxBytes)...), picture.ErrUnreadable},
	} {
		if _, err := picture.Process(t.Context(), test.file); !errors.Is(err, test.want) {
			t.Errorf("%s: %v, want %v", name, err, test.want)
		} else if errors.Is(err, picture.ErrDecoderFault) {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func TestAGivenUpRequestStopsTheWork(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := picture.Process(ctx, picturetest.JPEG(t, 64, 48)); !errors.Is(err, context.Canceled) {
		t.Errorf("got %v", err)
	}
}

// The header alone decides whether a file is decoded, so the memory worked out
// from it must hold: this measures what making the copies of each kind of file
// really allocates. It is not parallel, because it reads the process's counters.
func TestTheMemoryWorkedOutFromTheHeaderHolds(t *testing.T) {
	const width, height, slack = 2000, 1500, 1 << 20
	wide := image.NewNRGBA64(image.Rect(0, 0, width, height))
	files := map[string][]byte{
		"png":                       picturetest.PNG(t, picturetest.Corners(width, height)),
		"png of 16 bits":            picturetest.PNG(t, wide),
		"lossless webp":             picturetest.FlatWebP(width, height),
		"png of 1 row":              picturetest.WideRow(t, 65_535, 1, 8),
		"png of 1 row of 16 bits":   picturetest.WideRow(t, 65_535, 1, 16),
		"png of 16 rows of 16 bits": picturetest.WideRow(t, 65_535, 16, 16),
		"the widest png":            picturetest.WideRow(t, 65_535, 300, 16),
	}
	for name, sampling := range map[string][]byte{
		"grey jpeg": {0x11}, "jpeg 420": {0x22, 0x11, 0x11}, "jpeg 444": {0x11, 0x11, 0x11}, "jpeg 410": {0x42, 0x11, 0x11},
		"jpeg 1x2 colours": {0x24, 0x11, 0x11}, "jpeg uneven": {0x22, 0x12, 0x21}, "jpeg dark first": {0x11, 0x22, 0x22},
		"jpeg cmyk": {0x11, 0x11, 0x11, 0x11}, "jpeg cmyk 420": {0x22, 0x11, 0x11, 0x22},
	} {
		flat := picturetest.Flat{Width: width, Height: height, Sampling: sampling}
		files[name] = picturetest.FlatJPEG(flat)
		flat.Progressive = true
		files["progressive "+name] = picturetest.FlatJPEG(flat)
		if len(sampling) == 3 && !strings.Contains(name, "uneven") && !strings.Contains(name, "dark") {
			flat.RGB = true
			files["progressive rgb "+name] = picturetest.FlatJPEG(flat)
		}
	}
	for name, file := range files {
		memory, err := picture.MemoryForTest(file)
		if err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		var before, after runtime.MemStats
		runtime.ReadMemStats(&before)
		if _, err := picture.Process(t.Context(), file); err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		runtime.ReadMemStats(&after)
		used := int64(after.TotalAlloc - before.TotalAlloc)
		t.Logf("%-32s %6.1f MB, %6.1f worked out", name, float64(used)/1e6, float64(memory)/1e6)
		if used > memory+slack {
			t.Errorf("%s: it allocates %d bytes, and the header says %d", name, used, memory)
		}
	}
}

// 8160 by 6144 is what cameras call 50 megapixels.
func TestTheSizesOfCamerasAreAccepted(t *testing.T) {
	for name, file := range map[string][]byte{
		"50 megapixels":              picturetest.FlatJPEG(picturetest.Flat{Width: 8160, Height: 6144, Sampling: []byte{0x22, 0x11, 0x11}}),
		"12 megapixels lossless":     picturetest.PhoneWebP(),
		"12 megapixels, see-through": picturetest.PhoneAlphaWebP(),
		"12 megapixels progressive":  picturetest.FlatJPEG(picturetest.Flat{Width: 4032, Height: 3024, Sampling: []byte{0x11, 0x11, 0x11}, Progressive: true, Scans: 12}),
	} {
		if _, err := picture.Process(t.Context(), file); err != nil {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func FuzzProcess(f *testing.F) {
	f.Add(picturetest.Photo(f, 40, 30, 6))
	f.Add(picturetest.PNGWithEXIF(f, picturetest.Corners(40, 30), 3))
	f.Add(picturetest.LossyWebP())
	f.Add(picturetest.LossyAlphaWebP())
	f.Add(picturetest.EXIFWebP(8))
	f.Add(picturetest.AnimatedWebP())
	f.Add(picturetest.FlatJPEG(picturetest.Flat{Width: 40, Height: 40, Sampling: []byte{0x22, 0x11, 0x11}, Progressive: true}))
	f.Fuzz(func(t *testing.T, file []byte) {
		copies, err := picture.Process(t.Context(), file)
		if err != nil {
			if errors.Is(err, picture.ErrDecoderFault) {
				t.Fatal(err)
			}
			return
		}
		if copies.Width > picture.LargeSide || copies.Height > picture.LargeSide || len(copies.Large) == 0 || len(copies.Small) == 0 {
			t.Fatalf("%dx%d", copies.Width, copies.Height)
		}
	})
}
