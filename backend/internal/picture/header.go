package picture

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"image/jpeg"

	"golang.org/x/image/webp"
)

type format int

const (
	formatJPEG format = iota + 1
	formatPNG
	formatWebP
)

// header is what a file says of itself, read without decoding it.
type header struct {
	format        format
	width, height int
	// memory is what making the copies takes at most, in bytes: the decoding,
	// the strip of scale, and the copies themselves.
	memory int64
	// displayP3 says that the colours are Display P3 and not sRGB.
	displayP3 bool
	// orientation is the EXIF one, 1 to 8. 1 is upright.
	orientation int
}

func (h header) affordable() error {
	if h.width <= 0 || h.height <= 0 {
		return fmt.Errorf("%dx%d pixels: %w", h.width, h.height, ErrUnreadable)
	}
	if pixels := int64(h.width) * int64(h.height); max(h.width, h.height) > MaxSide || pixels > MaxPixels || h.memory > MaxDecodeMemory {
		return fmt.Errorf("%d pixels, %d bytes to decode: %w", pixels, h.memory, ErrTooManyPixels)
	}
	return nil
}

const pngSignature = "\x89PNG\r\n\x1a\n"

// readHeader recognises the format from the first bytes, whatever the file was
// called and whatever type it was sent as.
func readHeader(file []byte) (h header, err error) {
	switch {
	case bytes.HasPrefix(file, []byte("\xff\xd8\xff")):
		h, err = readJPEG(file)
	case bytes.HasPrefix(file, []byte(pngSignature)):
		h, err = readPNG(file)
	case len(file) >= 12 && string(file[:4]) == "RIFF" && string(file[8:12]) == "WEBP":
		h, err = readWebP(file)
	default:
		err = ErrUnsupported
	}
	if err != nil {
		return header{}, err
	}
	h.memory += 4*int64(h.width)*stripRows + copiesMemory
	return h, nil
}

// copiesMemory is what the two copies take at most, as pixels, turned, and as
// the files written from them.
const copiesMemory = 2*4*LargeSide*LargeSide + 8<<20

const (
	jpegRST0  = 0xd0
	jpegRST7  = 0xd7
	jpegEOI   = 0xd9
	jpegSOS   = 0xda
	jpegAPP1  = 0xe1
	jpegAPP2  = 0xe2
	jpegAPP14 = 0xee
	jpegSOF0  = 0xc0
	jpegSOF1  = 0xc1
	jpegSOF2  = 0xc2
)

// readJPEG walks the segments of a JPEG file, up to its end.
func readJPEG(file []byte) (header, error) {
	h := header{format: formatJPEG, orientation: 1}
	config, err := jpeg.DecodeConfig(bytes.NewReader(file))
	if err != nil {
		return header{}, fmt.Errorf("%w: %w", ErrUnreadable, err)
	}
	h.width, h.height = config.Width, config.Height

	var frame []byte
	scans, progressive, adobeRGB, oriented := 0, false, false, false
	drawn := map[byte]bool{}
	for at := 2; at+1 < len(file); {
		// Bytes between two segments, and the drawing itself, are skipped: in
		// both, an 0xff that is no marker is followed by a zero.
		marker := file[at+1]
		if file[at] != 0xff || marker == 0 || marker == 0xff || (marker >= jpegRST0 && marker <= jpegRST7) {
			at++
			continue
		}
		if marker == jpegEOI {
			break
		}
		if at+4 > len(file) {
			break
		}
		end := at + 2 + int(binary.BigEndian.Uint16(file[at+2:]))
		if end < at+4 || end > len(file) {
			return header{}, fmt.Errorf("%w: a segment goes past the end", ErrUnreadable)
		}
		segment := file[at+4 : end]
		switch marker {
		case jpegSOF0, jpegSOF1, jpegSOF2:
			if frame != nil {
				return header{}, fmt.Errorf("%w: more than one frame", ErrUnreadable)
			}
			frame, progressive = segment, marker == jpegSOF2
		case jpegSOS:
			// Only a progressive file draws a part of the picture again. The
			// decoder does so for any, at the full price each time.
			if scans++; scans > maxScans {
				return header{}, fmt.Errorf("drawn in more than %d passes: %w", maxScans, ErrTooManyPixels)
			}
			if len(segment) == 0 || len(segment) < 1+2*int(segment[0]) {
				return header{}, fmt.Errorf("%w: no whole scan", ErrUnreadable)
			}
			for i := range int(segment[0]) {
				component := segment[1+2*i]
				if drawn[component] && !progressive {
					return header{}, fmt.Errorf("%w: a part is drawn twice", ErrUnreadable)
				}
				drawn[component] = true
			}
		case jpegAPP1:
			if exif, ok := bytes.CutPrefix(segment, []byte("Exif\x00\x00")); ok && !oriented {
				h.orientation, oriented = exifOrientation(exif), true
			}
		case jpegAPP2:
			// A long profile is cut into parts. That of Display P3 is short.
			if profile, ok := bytes.CutPrefix(segment, []byte("ICC_PROFILE\x00\x01\x01")); ok {
				h.displayP3 = isDisplayP3(profile)
			}
		case jpegAPP14:
			// Adobe's note that the colours are not YCbCr.
			if bytes.HasPrefix(segment, []byte("Adobe")) && len(segment) >= 12 && segment[11] == 0 {
				adobeRGB = true
			}
		}
		at = end
	}
	h.memory, err = jpegMemory(frame, progressive, adobeRGB, h.width, h.height)
	return h, err
}

// jpegMemory works out what image/jpeg allocates for a frame: one byte a
// sample, four more a sample when the file is progressive (it keeps the
// coefficients of the whole picture until the last pass), and a second image
// of four bytes a pixel for the colours that are not YCbCr.
func jpegMemory(frame []byte, progressive, adobeRGB bool, width, height int) (int64, error) {
	if len(frame) < 6 || len(frame) < 6+3*int(frame[5]) {
		return 0, fmt.Errorf("%w: no whole frame", ErrUnreadable)
	}
	if h, w := int(binary.BigEndian.Uint16(frame[1:])), int(binary.BigEndian.Uint16(frame[3:])); w != width || h != height {
		return 0, fmt.Errorf("%w: two sizes", ErrUnreadable)
	}
	components := int(frame[5])
	var samples, maxH, maxV int64
	for i := range components {
		h, v := int64(frame[7+3*i]>>4), int64(frame[7+3*i]&0x0f)
		samples += h * v
		maxH, maxV = max(maxH, h), max(maxV, v)
	}
	if samples == 0 {
		return 0, fmt.Errorf("%w: no samples", ErrUnreadable)
	}
	// The decoder works on whole blocks.
	blocks := ((int64(width) + 8*maxH - 1) / (8 * maxH)) * ((int64(height) + 8*maxV - 1) / (8 * maxV))
	full := blocks * 64 * maxH * maxV
	planes := blocks * 64 * samples
	// Unusual samplings are stored without subsampling.
	memory := planes
	if components > 1 && !usualSampling(frame) {
		memory = full * int64(components)
	}
	if progressive {
		memory += 4 * planes
	}
	if components == 4 || (components == 3 && (adobeRGB || namedRGB(frame))) {
		memory += 4 * full
	}
	return memory, nil
}

// usualSampling says whether image.YCbCr has the file's sampling: the
// brightness stored whole, and the two colours alike, at a ratio it knows.
func usualSampling(frame []byte) bool {
	luma, blue, red := frame[7], frame[10], frame[13]
	if blue != red || blue>>4 == 0 || blue&0x0f == 0 {
		return false
	}
	across, down := (luma>>4)/(blue>>4), (luma&0x0f)/(blue&0x0f)
	return (across == 1 || across == 2 || across == 4) && (down == 1 || down == 2)
}

// namedRGB says whether the components are called R, G and B.
func namedRGB(frame []byte) bool {
	return frame[6] == 'R' && frame[9] == 'G' && frame[12] == 'B'
}

// readPNG reads the first chunk, and looks for an EXIF one. A PNG that moves
// holds a still picture too, which is the one image/png decodes.
func readPNG(file []byte) (header, error) {
	h := header{format: formatPNG, orientation: 1}
	const first = len(pngSignature) + 8 // the length and the name of a chunk
	if len(file) < first+13 || string(file[len(pngSignature)+4:first]) != "IHDR" {
		return header{}, fmt.Errorf("%w: no header", ErrUnreadable)
	}
	info := file[first:]
	width, height := binary.BigEndian.Uint32(info), binary.BigEndian.Uint32(info[4:])
	if width > MaxSide || height > MaxSide {
		return header{}, fmt.Errorf("%dx%d pixels: %w", width, height, ErrTooManyPixels)
	}
	h.width, h.height = int(width), int(height)

	// Four bytes a pixel, whatever the colours, and eight with 16 bits a
	// colour. An interlaced file is decoded in passes, each an image of its
	// own next to the whole one.
	// The rows are unpacked one by one, each next to the one before.
	h.memory = 4*int64(width)*int64(height) + 8*int64(width)
	if info[8] == 16 {
		h.memory *= 2
	}
	if info[12] != 0 {
		h.memory *= 2
	}

	oriented, profiled := false, false
	for at := len(pngSignature); at+8 <= len(file); {
		length, name := int64(binary.BigEndian.Uint32(file[at:])), string(file[at+4:at+8])
		end := int64(at) + 8 + length
		if end > int64(len(file)) || name == "IEND" {
			break
		}
		switch {
		case name == "eXIf" && !oriented:
			h.orientation, oriented = exifOrientation(file[at+8:end]), true
		case name == "iCCP" && !profiled:
			h.displayP3, profiled = isDisplayP3(unpackProfile(file[at+8:end])), true
		}
		at = int(end) + 4 // its checksum
	}
	return h, nil
}

// webpTables is what the decoder allocates at most for the codes of a lossless
// WebP, whatever its size: 2600 groups, the most it accepts, of 52 kB.
const webpTables = 136_000_000

// readWebP reads the size, and refuses a WebP that moves: it has no still
// picture to fall back on.
func readWebP(file []byte) (header, error) {
	h := header{format: formatWebP, orientation: 1}
	bytesPerPixel, tables := int64(2), int64(0) // lossy: one and a half
	for at := 12; at+8 <= len(file); {
		name, length := string(file[at:at+4]), int64(binary.LittleEndian.Uint32(file[at+4:]))
		end := min(int64(at)+8+length, int64(len(file)))
		content := file[at+8 : end]
		switch name {
		case "ANIM", "ANMF":
			return header{}, fmt.Errorf("a WebP that moves: %w", ErrUnsupported)
		case "ALPH":
			// The transparency is unpacked as a lossless picture of its own, and
			// then copied to one byte a pixel.
			bytesPerPixel, tables = max(bytesPerPixel, 10), webpTables
		case "VP8L":
			// Four bytes a pixel, as much again for a picture with a palette,
			// and the tiles that say how each part is packed.
			bytesPerPixel, tables = max(bytesPerPixel, 9), webpTables
		case "ICCP":
			h.displayP3 = isDisplayP3(content)
		case "EXIF":
			content = bytes.TrimPrefix(content, []byte("Exif\x00\x00"))
			h.orientation = exifOrientation(content)
		}
		at = int(end + length%2)
	}
	config, err := webp.DecodeConfig(bytes.NewReader(file))
	if err != nil {
		return header{}, fmt.Errorf("%w: %w", ErrUnreadable, err)
	}
	h.width, h.height = config.Width, config.Height
	h.memory = tables + bytesPerPixel*int64(h.width)*int64(h.height)
	return h, nil
}

// exifOrientation reads the one thing the app wants from the camera's notes:
// how the camera was held. Anything it does not understand means upright.
func exifOrientation(exif []byte) int {
	const upright, orientationTag, shortType = 1, 0x0112, 3
	if len(exif) < 8 {
		return upright
	}
	var order binary.ByteOrder
	switch string(exif[:4]) {
	case "II*\x00":
		order = binary.LittleEndian
	case "MM\x00*":
		order = binary.BigEndian
	default:
		return upright
	}
	directory := int64(order.Uint32(exif[4:]))
	if directory+2 > int64(len(exif)) {
		return upright
	}
	entries := exif[directory+2:]
	for range order.Uint16(exif[directory:]) {
		if len(entries) < 12 {
			return upright
		}
		if order.Uint16(entries) == orientationTag {
			value := int(order.Uint16(entries[8:]))
			if order.Uint16(entries[2:]) != shortType || value < 1 || value > 8 {
				return upright
			}
			return value
		}
		entries = entries[12:]
	}
	return upright
}
