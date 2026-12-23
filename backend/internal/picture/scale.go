package picture

import (
	"image"
	"image/color"
	"image/draw"
)

// stripRows is how many rows of the source are turned into plain colours at a
// time. A picture of more rows than that never exists twice in memory, and one
// of fewer is small, because no side is longer than MaxSide.
const stripRows = 16

// scale draws a picture on a white background, at most side pixels long and
// never larger than it was. Each pixel is the average of the ones it covers.
func scale(from image.Image, side int) *image.RGBA {
	bounds := from.Bounds()
	width, height := bounds.Dx(), bounds.Dy()
	toWidth, toHeight := fit(width, height, side)
	to := image.NewRGBA(image.Rect(0, 0, toWidth, toHeight))

	white := image.NewUniform(color.White)
	strip := image.NewRGBA(image.Rect(0, 0, width, min(stripRows, height)))
	// Lengths are counted in whole units, so that nothing is lost: across, a
	// pixel of the source is toWidth units and one of the copy is width; down,
	// toHeight and height.
	row := make([]uint64, 3*toWidth)
	sums := make([]uint64, 3*toWidth)
	total := uint64(width) * uint64(height)
	toY, room := 0, height

	for top := 0; top < height; top += stripRows {
		rows := min(stripRows, height-top)
		if video, ok := from.(videoRange); ok {
			video.draw(strip, top, rows)
		} else {
			area := image.Rect(0, 0, width, rows)
			draw.Draw(strip, area, white, image.Point{}, draw.Src)
			draw.Draw(strip, area, from, bounds.Min.Add(image.Pt(0, top)), draw.Over)
		}
		for y := range rows {
			averageRow(row, strip.Pix[y*strip.Stride:][:4*width], width, toWidth)
			for left := toHeight; left > 0; {
				part := min(left, room)
				for i, value := range row {
					sums[i] += value * uint64(part)
				}
				left -= part
				if room -= part; room > 0 {
					continue
				}
				line := to.Pix[toY*to.Stride:][:4*toWidth]
				for x := range toWidth {
					for c := range 3 {
						line[4*x+c] = uint8((sums[3*x+c] + total/2) / total)
					}
					line[4*x+3] = 0xff
				}
				clear(sums)
				toY, room = toY+1, height
			}
		}
	}
	return to
}

// averageRow shrinks one row across: each value is the sum of the pixels it
// covers, times the units covered.
func averageRow(row []uint64, pixels []byte, width, toWidth int) {
	clear(row)
	x, room := 0, width
	for i := 0; i < len(pixels); i += 4 {
		red, green, blue := uint64(pixels[i]), uint64(pixels[i+1]), uint64(pixels[i+2])
		for left := toWidth; left > 0; {
			part := min(left, room)
			row[3*x] += red * uint64(part)
			row[3*x+1] += green * uint64(part)
			row[3*x+2] += blue * uint64(part)
			left -= part
			if room -= part; room == 0 {
				x, room = x+1, width
			}
		}
	}
}

// fit keeps the proportions, with at least one pixel each way.
func fit(width, height, side int) (int, int) {
	longest := max(width, height)
	if longest <= side {
		return width, height
	}
	shrink := func(length int) int { return max(1, (length*side+longest/2)/longest) }
	return shrink(width), shrink(height)
}

// orient turns and mirrors a picture the way its EXIF orientation says it is
// to be shown.
func orient(from *image.RGBA, orientation int) *image.RGBA {
	if orientation <= 1 || orientation > 8 {
		return from
	}
	width, height := from.Rect.Dx(), from.Rect.Dy()
	toWidth, toHeight := width, height
	if orientation >= 5 {
		toWidth, toHeight = height, width
	}
	to := image.NewRGBA(image.Rect(0, 0, toWidth, toHeight))
	for y := range toHeight {
		for x := range toWidth {
			var fromX, fromY int
			switch orientation {
			case 2: // mirrored
				fromX, fromY = width-1-x, y
			case 3: // upside down
				fromX, fromY = width-1-x, height-1-y
			case 4: // upside down and mirrored
				fromX, fromY = x, height-1-y
			case 5: // mirrored, then a quarter turn
				fromX, fromY = y, x
			case 6: // to be turned a quarter clockwise
				fromX, fromY = y, height-1-x
			case 7: // mirrored, then a quarter turn the other way
				fromX, fromY = width-1-y, height-1-x
			case 8: // to be turned a quarter the other way
				fromX, fromY = width-1-y, x
			}
			copy(to.Pix[to.PixOffset(x, y):][:4], from.Pix[from.PixOffset(fromX, fromY):][:4])
		}
	}
	return to
}
