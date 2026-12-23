package service

import (
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// The text members type: place names, task titles, task notes. One rule
// decides what may be in them, so that what other members, and their
// agents, read is what people see: no control characters, no invisible
// characters, no runs of joiners or selectors. It does not make hiding
// impossible: one zero-width joiner or non-joiner is accepted between any
// two visible characters, in any script, so a text can still carry about
// one hidden bit per gap between visible characters (a decided residue; see
// misplacedJoiner).

// lineProblem is why cleanLine refused a text.
type lineProblem int

const (
	lineOK       lineProblem = iota
	lineBlank                // empty once trimmed, or no visible character
	lineTooLong              // more characters than allowed
	lineUnusable             // a control, separator or invisible character
)

// cleanLine returns a one-line text ready to store: normalised (Unicode
// NFC), every space separator turned into one ordinary space (runs
// collapse) and the space separators at the ends dropped. It must then be 1
// to maxChars characters with at least one visible one, and hold no control
// character, line or paragraph separator, or invisible character, at the
// ends as anywhere (see unusableInText; only the joiners emoji and some
// scripts need, between two visible characters, and a variation selector
// right after a character, are allowed). Otherwise it returns why, checked
// in that order.
func cleanLine(s string, maxChars int) (string, lineProblem) {
	s = unifySpaces(norm.NFC.String(s))
	n := utf8.RuneCountInString(s)
	switch {
	case n == 0:
		return "", lineBlank
	case n > maxChars:
		return "", lineTooLong
	case strings.ContainsFunc(s, unusableInText), misplacedSelector(s), misplacedJoiner(s):
		return "", lineUnusable
	case !strings.ContainsFunc(s, visibleInName):
		return "", lineBlank
	}
	return s, lineOK
}

// cleanLines returns a text of several lines ready to store, under the rule
// of cleanLine with line breaks allowed: normalised (Unicode NFC), every
// line ending written as one line feed, every space separator turned into an
// ordinary space (runs are kept: they may line things up), and the spaces
// and blank lines around the whole text trimmed. A text left empty is ""
// with lineOK: no text at all. Otherwise it is at most maxChars characters,
// holds no control character but the line feed, no line or paragraph
// separator and no invisible character (the joiners and selectors as in
// cleanLine), and at least one visible character: a text of only invisible
// characters is refused, not taken for no text.
func cleanLines(s string, maxChars int) (string, lineProblem) {
	s = norm.NFC.String(s)
	s = strings.NewReplacer("\r\n", "\n", "\r", "\n").Replace(s)
	s = strings.Map(func(r rune) rune {
		if unicode.Is(unicode.Zs, r) {
			return ' '
		}
		return r
	}, s)
	s = strings.Trim(s, " \n")
	if s == "" {
		return "", lineOK
	}
	switch {
	case utf8.RuneCountInString(s) > maxChars:
		return "", lineTooLong
	case strings.ContainsFunc(s, func(r rune) bool { return r != '\n' && unusableInText(r) }):
		return "", lineUnusable
	}
	for _, line := range strings.Split(s, "\n") {
		if misplacedSelector(line) || misplacedJoiner(line) {
			return "", lineUnusable
		}
	}
	if !strings.ContainsFunc(s, visibleInName) {
		return "", lineUnusable
	}
	return s, lineOK
}

// unifySpaces turns every Unicode space separator (category Zs: no-break,
// thin, ideographic space and the like) into an ordinary space, collapses
// each run of spaces into one, and drops the spaces at both ends, so that
// texts that only differ by how their spaces are written are the same text.
// Tabs, line breaks and other controls are left alone, at the ends too: they
// are refused later, and must not be trimmed away before that.
func unifySpaces(s string) string {
	var b strings.Builder
	space := false
	for _, r := range s {
		if unicode.Is(unicode.Zs, r) {
			space = true
			continue
		}
		if space && b.Len() > 0 {
			b.WriteByte(' ')
		}
		space = false
		b.WriteRune(r)
	}
	return b.String()
}

// misplacedSelector reports whether name has a variation selector that is
// not U+FE0E or U+FE0F placed directly after a character that is visible
// itself (so not at the start, not after another selector or a joiner). With
// at most one per character the selectors cannot carry hidden text.
func misplacedSelector(name string) bool {
	prev := rune(-1)
	for _, r := range name {
		if isVariationSelector(r) && (!isEmojiSelector(r) || prev < 0 || !visibleInName(prev)) {
			return true
		}
		prev = r
	}
	return false
}

// misplacedJoiner reports whether s has a zero-width joiner or non-joiner
// that is not between two visible characters: one at the start or the end,
// or next to a space, a line break or another joiner. Directly before it may
// also stand an emoji variation selector that is itself in its place (as in
// a red heart joined to fire). Emoji sequences (ZWJ) and Persian words (ZWNJ)
// fit that rule. What it guarantees: no runs of joiners and none at an edge
// of a text, a line or a word. What it does not: a single joiner between two
// visible characters is accepted whatever the script, even where it shows
// nothing (between two Latin letters), so each such gap can still hold one
// of three choices (none, ZWJ, ZWNJ) unseen. That residue is accepted.
func misplacedJoiner(s string) bool {
	runes := []rune(s)
	for i, r := range runes {
		if !isJoiner(r) {
			continue
		}
		if i == 0 || i == len(runes)-1 || !visibleInName(runes[i+1]) {
			return true
		}
		prev := runes[i-1]
		if isEmojiSelector(prev) && i >= 2 {
			prev = runes[i-2]
		}
		if !visibleInName(prev) {
			return true
		}
	}
	return false
}

// isJoiner is the zero-width joiner or non-joiner.
func isJoiner(r rune) bool { return r == '\u200C' || r == '\u200D' }

// unusableInText is stricter than a member's name: place names and task
// texts are also read by agents, so text people cannot see must not hide in
// them, and two rooms must not look the same while being different. Not allowed: what
// a member's name refuses, every formatting character (soft hyphen,
// zero-width space, word joiner, tag characters...), every other
// default-ignorable code point (Hangul fillers, the combining grapheme
// joiner, Khmer inherent vowels, Mongolian and other variation selectors),
// the blank Braille pattern, and the line and paragraph separators. Two
// exceptions: the zero-width joiner and non-joiner (emoji sequences,
// Persian), whose place misplacedJoiner checks, and U+FE0E and U+FE0F,
// whose place misplacedSelector checks.
func unusableInText(r rune) bool {
	switch r {
	case '\u200C', '\u200D', '\uFE0E', '\uFE0F':
		return false
	}
	return unusableInName(r) || unicode.Is(unicode.Cf, r) || unicode.Is(unicode.Zl, r) || unicode.Is(unicode.Zp, r) ||
		isDefaultIgnorable(r) || r == '\u2800'
}
