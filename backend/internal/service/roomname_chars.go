package service

import "unicode"

// defaultIgnorable is Unicode's Default_Ignorable_Code_Point property
// (DerivedCoreProperties.txt, Unicode 15): the code points a renderer shows
// as nothing when it has no glyph for them. Go's unicode package has no
// table for the whole property (only Other_Default_Ignorable_Code_Point, the
// part that is not Cf or a variation selector), so it is listed here, once.
// TestInvisibleCharactersAreRefusedInRoomNames refuses every code point of
// those two tables (and of Cf) in a name, so a gap here fails that test.
var defaultIgnorable = &unicode.RangeTable{
	R16: []unicode.Range16{
		{Lo: 0x00AD, Hi: 0x00AD, Stride: 1}, // soft hyphen
		{Lo: 0x034F, Hi: 0x034F, Stride: 1}, // combining grapheme joiner
		{Lo: 0x061C, Hi: 0x061C, Stride: 1}, // Arabic letter mark
		{Lo: 0x115F, Hi: 0x1160, Stride: 1}, // Hangul choseong and jungseong fillers
		{Lo: 0x17B4, Hi: 0x17B5, Stride: 1}, // Khmer inherent vowels
		{Lo: 0x180B, Hi: 0x180F, Stride: 1}, // Mongolian free variation selectors
		{Lo: 0x200B, Hi: 0x200F, Stride: 1}, // zero-width space, joiners, direction marks
		{Lo: 0x202A, Hi: 0x202E, Stride: 1}, // bidirectional embeddings
		{Lo: 0x2060, Hi: 0x206F, Stride: 1}, // word joiner, invisible operators, deprecated controls
		{Lo: 0x3164, Hi: 0x3164, Stride: 1}, // Hangul filler
		{Lo: 0xFE00, Hi: 0xFE0F, Stride: 1}, // variation selectors
		{Lo: 0xFEFF, Hi: 0xFEFF, Stride: 1}, // byte order mark
		{Lo: 0xFFA0, Hi: 0xFFA0, Stride: 1}, // halfwidth Hangul filler
		{Lo: 0xFFF0, Hi: 0xFFF8, Stride: 1}, // unassigned
	},
	R32: []unicode.Range32{
		{Lo: 0x1BCA0, Hi: 0x1BCA3, Stride: 1}, // shorthand format controls
		{Lo: 0x1D173, Hi: 0x1D17A, Stride: 1}, // musical symbol format controls
		{Lo: 0xE0000, Hi: 0xE0FFF, Stride: 1}, // tags, variation selectors supplement, unassigned
	},
}

// isDefaultIgnorable reports whether r is a default-ignorable code point.
func isDefaultIgnorable(r rune) bool { return unicode.Is(defaultIgnorable, r) }

// isVariationSelector reports whether r is a variation selector that the
// place names refuse, or may allow at the right place (U+FE0E and U+FE0F).
func isVariationSelector(r rune) bool {
	return r >= 0xFE00 && r <= 0xFE0F || r >= 0xE0100 && r <= 0xE01EF
}

// isEmojiSelector reports whether r is the text (U+FE0E) or emoji (U+FE0F)
// presentation selector, the only variation selectors a place name accepts.
func isEmojiSelector(r rune) bool { return r == 0xFE0E || r == 0xFE0F }

// stripIgnorable returns s without its default-ignorable code points.
func stripIgnorable(s string) string {
	out := make([]rune, 0, len(s))
	for _, r := range s {
		if !isDefaultIgnorable(r) {
			out = append(out, r)
		}
	}
	return string(out)
}
