// Package picture turns the file a member sends into the two JPEG copies the
// app keeps: it recognises the format from the content, refuses what could
// harm the server before decoding it, decodes it, applies the orientation the
// camera noted, and writes new files from the pixels alone. Nothing of the
// file that was sent goes into the copies: no metadata, no colour profile, no
// bytes of its own.
//
// It reads and writes memory only: never a file, a database or a log.
package picture

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image"
	"image/jpeg"
	"image/png"
	"io"
	"runtime/debug"
	"time"

	"golang.org/x/image/webp"
)

const (
	// MaxBytes is the largest file a member may send.
	MaxBytes = 10_000_000
	// LargeSide and SmallSide are the longest sides of the two copies, in
	// pixels. A smaller picture is not enlarged.
	LargeSide = 1600
	SmallSide = 320
	// MaxPixels is the most pixels a file may declare: a phone photo of 50
	// megapixels (8160 by 6144) is accepted.
	MaxPixels = 51_000_000
	// MaxSide is the longest side a file may declare, whatever its format: the
	// most a JPEG can have. Decoders hold whole rows, so a file of few rows costs
	// memory by its width.
	MaxSide = 65_535
	// MaxDecodeMemory is the most memory, in bytes, making the copies of a file
	// may take. It is worked out from the file's header (see header.go), because
	// the same number of pixels costs up to ten times more in one format than
	// in another. It is what bounds the server's memory; MaxPixels bounds the
	// time.
	MaxDecodeMemory = 288 << 20
	// maxScans is how many passes a progressive JPEG may draw its picture in.
	// Encoders write about ten. Each pass goes over the whole picture and can
	// cost a few bytes only, so a small file could otherwise keep a processor
	// busy for minutes.
	maxScans = 30
	// decodeTime is how long the decoding of one file may take.
	decodeTime = 20 * time.Second
	// quality of the JPEG copies.
	quality = 82
	// largeDecode is the memory from which a decoding is worth giving back to
	// the system at once, instead of when the runtime sees fit.
	largeDecode = 32 << 20
)

var (
	// ErrUnsupported: the content is not a JPEG, a PNG or a still WebP.
	ErrUnsupported = errors.New("not a JPEG, PNG or still WebP picture")
	// ErrUnreadable: it says it is one of those, and cannot be decoded.
	ErrUnreadable = errors.New("the picture cannot be read")
	// ErrTooManyPixels: decoding it would take too much memory or time.
	ErrTooManyPixels = errors.New("the picture has too many pixels")
	// ErrDecoderFault comes with ErrUnreadable when the decoder itself failed
	// on the file instead of refusing it: worth a look by the operator.
	ErrDecoderFault = errors.New("the picture decoder failed")
)

// Copies are the two JPEG files made from a picture, and the size in pixels of
// the large one.
type Copies struct {
	Large, Small  []byte
	Width, Height int
}

// Process makes the two copies from the bytes of a file. It keeps no reference
// to them.
func Process(ctx context.Context, file []byte) (Copies, error) {
	if len(file) > MaxBytes {
		return Copies{}, fmt.Errorf("a file of %d bytes: %w", len(file), ErrUnreadable)
	}
	header, err := readHeader(file)
	if err != nil {
		return Copies{}, err
	}
	if err := header.affordable(); err != nil {
		return Copies{}, err
	}
	if header.memory >= largeDecode {
		// The next picture must not find this one's memory still taken.
		defer debug.FreeOSMemory()
	}
	large, err := decodeAndScale(ctx, file, header)
	if err != nil {
		return Copies{}, err
	}
	large = orient(large, header.orientation)
	small := scale(large, SmallSide)

	copies := Copies{Width: large.Rect.Dx(), Height: large.Rect.Dy()}
	if copies.Large, err = encode(large); err != nil {
		return Copies{}, err
	}
	if copies.Small, err = encode(small); err != nil {
		return Copies{}, err
	}
	return copies, nil
}

// decodeAndScale is apart so that the full-size pixels are garbage when it
// returns.
func decodeAndScale(ctx context.Context, file []byte, header header) (*image.RGBA, error) {
	decoding, cancel := context.WithTimeout(ctx, decodeTime)
	defer cancel()
	decoded, err := decode(decoding, file, header.format)
	if err != nil {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		if decoding.Err() != nil {
			return nil, fmt.Errorf("decoding took more than %s: %w", decodeTime, ErrTooManyPixels)
		}
		return nil, err
	}
	if size := decoded.Bounds().Size(); size.X != header.width || size.Y != header.height {
		return nil, fmt.Errorf("the header says %dx%d and the content %dx%d: %w",
			header.width, header.height, size.X, size.Y, ErrUnreadable)
	}
	large := scale(decoded, LargeSide)
	if header.displayP3 {
		toSRGB(large)
	}
	return large, nil
}

// decode runs the decoder of one format, never the one a registry would pick.
func decode(ctx context.Context, file []byte, format format) (decoded image.Image, err error) {
	defer func() {
		if fault := recover(); fault != nil {
			decoded, err = nil, fmt.Errorf("%w (%w): %v", ErrUnreadable, ErrDecoderFault, fault)
		}
	}()
	source := &watchedReader{ctx: ctx, from: bytes.NewReader(file)}
	switch format {
	case formatJPEG:
		decoded, err = jpeg.Decode(source)
	case formatPNG:
		decoded, err = png.Decode(source)
	case formatWebP:
		decoded, err = webp.Decode(source)
		switch lossy := decoded.(type) {
		case *image.YCbCr:
			decoded = videoRange{YCbCr: lossy}
		case *image.NYCbCrA:
			decoded = videoRange{YCbCr: &lossy.YCbCr, alpha: lossy.A, stride: lossy.AStride}
		}
	default:
		return nil, ErrUnsupported
	}
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrUnreadable, err)
	}
	return decoded, nil
}

// watchedReader stops a decoder whose time is up: the decoders take no context.
type watchedReader struct {
	ctx  context.Context //nolint:containedctx // the decoders take a reader and no context; it lives for one decoding
	from io.Reader
}

func (r *watchedReader) Read(p []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	return r.from.Read(p)
}

// encode writes a JPEG file. The encoder of the standard library writes the
// pixels and the tables to read them, and no metadata.
func encode(pixels *image.RGBA) ([]byte, error) {
	var file bytes.Buffer
	if err := jpeg.Encode(&file, pixels, &jpeg.Options{Quality: quality}); err != nil {
		return nil, fmt.Errorf("write the picture's copy: %w", err)
	}
	return file.Bytes(), nil
}
