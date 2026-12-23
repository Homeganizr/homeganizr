package service

import (
	"slices"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/cases"
	"golang.org/x/text/unicode/norm"
)

// How the names of things are compared: folded (no case, no accents), word
// by word, forgiving one mistake in a word. The work for one name is bounded
// by its length and by the constants below, whatever is searched for.
const (
	// maxFindWords is how many words of a search text count; more are left
	// out.
	maxFindWords = 8
	// maxFindLetters is how many letters of a word count, in a search text
	// and in a name alike.
	maxFindLetters = 40
	// fuzzyLetters is the length from which a word may hold a mistake.
	fuzzyLetters = 4
	// maxFolded is the most characters one character may become. One that
	// stands for more, such as the Arabic ligature that is a whole phrase of
	// 18, is left as it is: a name of 120 of them would cost as much as 18
	// names.
	maxFolded = 4
)

// folder folds names. It remembers what it worked out for each character, so
// it is for one goroutine and one task.
type folder struct {
	seen map[rune][]rune // what the characters that change become
	same []uint64        // one bit a character: folding leaves it alone
	utf8 []byte
}

func newFolder() *folder {
	return &folder{seen: map[rune][]rune{}, same: make([]uint64, unicode.MaxRune/64+1)}
}

// staysAsItIs reports whether folding leaves the character alone, as it does
// nearly all of them, and notes it.
func (f *folder) staysAsItIs(r rune) bool {
	f.utf8 = utf8.AppendRune(f.utf8[:0], r)
	if unicode.SimpleFold(r) != r || norm.NFKD.Properties(f.utf8).Decomposition() != nil || plainLetters[r] != "" ||
		0x0300 <= r && r <= 0x036F || isDefaultIgnorable(r) {
		return false
	}
	f.same[r/64] |= 1 << (r % 64)
	return true
}

// plainLetters are the letters that an accent-like stroke or a ligature is
// part of: Unicode does not take them apart.
var plainLetters = map[rune]string{
	'æ': "ae", 'œ': "oe", 'ø': "o", 'ł': "l", 'đ': "d", 'ð': "d", 'þ': "th", 'ı': "i", 'ħ': "h", 'ŧ': "t",
}

// fold appends s to dst without case, accents or invisible characters: "É"
// is "e", "œ" is "oe". Only the Latin, Greek and Cyrillic kind of accent is
// taken off; the marks other scripts write their vowels with stay.
func (f *folder) fold(dst []rune, s string) []rune {
	for _, r := range s {
		if r < 0x80 {
			if 'A' <= r && r <= 'Z' {
				r += 'a' - 'A'
			}
			dst = append(dst, r)
			continue
		}
		if f.same[r/64]&(1<<(r%64)) != 0 {
			dst = append(dst, r)
			continue
		}
		folded, ok := f.seen[r]
		if !ok {
			if f.staysAsItIs(r) {
				dst = append(dst, r)
				continue
			}
			folded = foldLetter(r)
			f.seen[r] = folded
		}
		dst = append(dst, folded...)
	}
	return dst
}

// foldLetter is fold for one character.
func foldLetter(r rune) []rune {
	var out []rune
	for _, c := range norm.NFKD.String(cases.Fold().String(norm.NFKD.String(string(r)))) {
		switch plain, ok := plainLetters[c]; {
		case ok:
			out = append(out, []rune(plain)...)
		case 0x0300 <= c && c <= 0x036F, isDefaultIgnorable(c):
		default:
			out = append(out, c)
		}
	}
	if len(out) > maxFolded {
		return []rune{r}
	}
	return out
}

// inWord reports whether a folded character is part of a word; anything else
// ends one.
func inWord(r rune) bool {
	if r < 0x80 {
		return 'a' <= r && r <= 'z' || '0' <= r && r <= '9'
	}
	return unicode.IsLetter(r) || unicode.IsNumber(r) || unicode.IsMark(r)
}

// words appends the words of a folded text to dst, each cut at
// maxFindLetters. They share the text's memory.
func words(dst [][]rune, text []rune) [][]rune {
	for i := 0; i < len(text); {
		if !inWord(text[i]) {
			i++
			continue
		}
		start := i
		for i < len(text) && inWord(text[i]) {
			i++
		}
		dst = append(dst, text[start:min(i, start+maxFindLetters)])
	}
	return dst
}

// finder looks for one search text in many names. It is for one goroutine.
type finder struct {
	folder *folder
	want   [][]rune
	// The last name's folded text and words, kept to use their memory again.
	text  []rune
	words [][]rune
}

// newFinder reads a search text: its first maxFindWords different words.
func newFinder(text string) *finder {
	f := &finder{folder: newFolder()}
	for _, w := range words(nil, f.folder.fold(nil, norm.NFC.String(text))) {
		if len(f.want) < maxFindWords && !slices.ContainsFunc(f.want, func(have []rune) bool { return slices.Equal(have, w) }) {
			f.want = append(f.want, w)
		}
	}
	return f
}

// How a word of the search was found, the closest first.
const (
	foundWord      = iota // it is a word of the name
	foundStart            // a word of the name starts with it
	foundInside           // it is inside a word of the name
	foundNear             // one mistake away from a word of the name
	foundNearStart        // one mistake away from the start of a word of the name
	notFound
)

// match reports whether every word of the search is in the name, and how far
// off the name is: 0 when each is there as written. After a match, f.text is
// the folded name.
func (f *finder) match(name string) (distance int, ok bool) {
	f.text = f.folder.fold(f.text[:0], name)
	f.words = words(f.words[:0], f.text)
	worst, sum := 0, 0
	for _, w := range f.want {
		best := notFound
		for _, in := range f.words {
			best = min(best, wordDistance(w, in, best))
			if best == foundWord {
				break
			}
		}
		if best > foundNear {
			best = min(best, f.spaceLeftOut(w))
		}
		if best == notFound {
			return 0, false
		}
		worst = max(worst, best)
		sum += best
	}
	// The worst word counts first: a name found as written comes before one
	// found with a mistake.
	return worst*notFound*maxFindWords + sum, true
}

// spaceLeftOut is how the word want is found in two neighbouring words of the
// last name written as one: "lightbulb" in "Light bulbs". The space is the
// one mistake; as in wordDistance, the start of a word needs one letter more.
func (f *finder) spaceLeftOut(want []rune) int {
	best := notFound
	if len(want) < fuzzyLetters {
		return best
	}
	for i := range max(len(f.words)-1, 0) {
		first, second := f.words[i], f.words[i+1]
		if len(first) >= len(want) || !slices.Equal(first, want[:len(first)]) {
			continue
		}
		rest := want[len(first):]
		if len(rest) > len(second) || !slices.Equal(rest, second[:len(rest)]) {
			continue
		}
		if len(rest) == len(second) {
			return foundNear
		}
		if len(want) > fuzzyLetters {
			best = foundNearStart
		}
	}
	return best
}

// wordDistance is how the word want is found in the word in; notFound when
// it is not, or no better than best.
func wordDistance(want, in []rune, best int) int {
	if len(want) <= len(in) && slices.Equal(want, in[:len(want)]) {
		if len(want) == len(in) {
			return foundWord
		}
		return foundStart
	}
	if best > foundInside && containsRunes(in, want) {
		return foundInside
	}
	// One mistake: at least one of the two words has fuzzyLetters letters,
	// and the start of a word needs one letter more to say something.
	if best > foundNear && len(want) >= fuzzyLetters-1 && max(len(want), len(in)) >= fuzzyLetters && oneMistake(want, in, false) {
		return foundNear
	}
	if best > foundNearStart && len(want) > fuzzyLetters && oneMistake(want, in, true) {
		return foundNearStart
	}
	return notFound
}

func containsRunes(in, want []rune) bool {
	for i := 0; i+len(want) <= len(in); i++ {
		if in[i] == want[0] && slices.Equal(in[i:i+len(want)], want) {
			return true
		}
	}
	return false
}

// oneMistake reports whether want is in with one letter wrong, missing, too
// many, or swapped with the next. With start, it is enough that in starts
// that way. It looks at each letter a fixed number of times.
func oneMistake(want, in []rune, start bool) bool {
	if d := len(in) - len(want); d < -1 || !start && d > 1 {
		return false
	}
	same := 0
	for same < len(want) && same < len(in) && want[same] == in[same] {
		same++
	}
	want, in = want[same:], in[same:]
	rest := func(w, i int) bool {
		if w > len(want) || i > len(in) {
			return false
		}
		a, b := want[w:], in[i:]
		if start && len(b) > len(a) {
			b = b[:len(a)]
		}
		return slices.Equal(a, b)
	}
	return rest(1, 1) || rest(1, 0) || rest(0, 1) ||
		len(want) > 1 && len(in) > 1 && want[0] == in[1] && want[1] == in[0] && rest(2, 2)
}
