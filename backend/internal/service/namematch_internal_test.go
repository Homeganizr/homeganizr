package service

import (
	"math/rand/v2"
	"strings"
	"testing"
	"unicode"
	"unicode/utf8"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestFinderFindsNames(t *testing.T) {
	for _, c := range []struct {
		search, name string
		want         bool
	}{
		{"drill", "Drill", true},
		{"DRILL", "Drill", true},
		{"ecurie", "Écurie", true},
		{"ÉCURIE", "ecurie", true},
		{"oeufs", "Œufs", true},
		{"strasse", "Straße", true},
		{"smorrebrod", "Smørrebrød", true},
		{"cre\u0301me", "Crème fraîche", true},
		{"bulb", "Lightbulbs", true},
		{"bulbs light", "Light bulbs E27", true},
		{"light drill", "Light bulbs", false},
		{"e27", "Light bulbs E27", true},
		{"dril", "Drill", true},
		{"dirll", "Drill", true},
		{"dishwhas", "Dishwasher tablets", true}, // still typing, with a mistake
		{"tent", "Tennis rackets", false},        // four letters and only a start
		{"bax", "Box", false},                    // too short to hold a mistake
		{"drxxl", "Drill", false},                // two mistakes
		{"shirt", "T-shirt", true},
		{"д", "Дрель", true},
		{"елка", "Ёлка", true},
		{"電", "電池", true},
		{"lightbulb", "Light bulb", true}, // the space is the mistake
		{"lightbul", "Old light bulbs", true},
		{"lightbolb", "Light bulb", false},
		{"lightold", "Light bulb old", false}, // not neighbours
		{"abc", "A bc", false},
		{"sofa", "So fa", true},
		{"sofa", "So far", false}, // four letters and only a start
	} {
		_, ok := newFinder(c.search).match(c.name)
		assert.Equal(t, c.want, ok, "%q in %q", c.search, c.name)
	}
	assert.Empty(t, newFinder(" !? ").want)
	assert.Len(t, newFinder(strings.Repeat("a b c d e f g h i j ", 5)).want, maxFindWords)
}

// No character makes a name much longer: what a search or a sort costs
// depends on the length of the names as folded.
func TestFoldingIsBounded(t *testing.T) {
	f := newFolder()
	for r := rune(0); r <= unicode.MaxRune; r++ {
		if n := len(f.fold(nil, string(r))); n > maxFolded {
			t.Fatalf("%U becomes %d characters", r, n)
		}
	}
	assert.Len(t, f.fold(nil, strings.Repeat("\uFDFA", maxItemNameChars)), maxItemNameChars)
	assert.Equal(t, "oe", itemNameKey("Œ"))
	assert.Equal(t, maxItemNameKey, utf8.RuneCountInString(itemNameKey(strings.Repeat("\u33C2", maxItemNameChars))))
}

// Every single mistake in ordinary household words of four letters or more
// still finds them: each letter replaced, left out or doubled by another, and
// each two neighbours swapped.
func TestFinderForgivesAnyOneMistake(t *testing.T) {
	for _, name := range []string{
		"Tent", "Rope", "Lamp", "Salt", "Soap", "Tape", "Bike", "Drill", "Flour", "Glue", "Torch", "Sugar", "Hammer",
		"Candles", "Blanket", "Batteries", "Screwdriver", "Dishwasher", "Écurie", "Crème", "Marteau", "Échelle", "Cajón", "Bombilla",
	} {
		word := string(newFolder().fold(nil, name))
		found := func(search, how string) {
			t.Helper()
			_, ok := newFinder(search).match("The old " + name + " (blue)")
			assert.True(t, ok, "%q for %q: %s", search, name, how)
		}
		for i := range word {
			for _, c := range "aeqz" {
				found(word[:i]+string(c)+word[i+1:], "a wrong letter")
				found(word[:i]+string(c)+word[i:], "one letter too many")
			}
			found(word[:i]+word[i+1:], "a missing letter")
			if i > 0 {
				found(word[:i-1]+word[i:i+1]+word[i-1:i]+word[i+1:], "two swapped")
			}
		}
		for _, c := range "aeqz" {
			found(word+string(c), "one letter too many")
		}
	}
}

func TestFinderPutsTheClosestFirst(t *testing.T) {
	f := newFinder("drill")
	last := -1
	for _, name := range []string{"Drill", "Drills", "Handdrill", "Grill"} {
		d, ok := f.match(name)
		require.True(t, ok, name)
		assert.Greater(t, d, last, name)
		last = d
	}
}

// worstNames are as many names as a household can have, each as long as it
// can be, made to cost the matcher the most.
func worstNames(kind string) []string {
	rng := rand.New(rand.NewPCG(1, 2))
	names := make([]string, 22000)
	for i := range names {
		var b strings.Builder
		switch kind {
		case "near words": // each word is one mistake away from words of the search
			for range 24 {
				b.WriteString([]string{"abcx ", "abxd ", "xbcd ", "axcd "}[rng.IntN(4)])
			}
		case "repeats": // each search starts at each letter
			b.WriteString(strings.Repeat("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaac", 3))
		case "every character":
			for range 120 {
				b.WriteRune(rune(0x00C0 + rng.IntN(0x2FFFF)))
			}
		case "single letters":
			b.WriteString(strings.Repeat("é ", 60))
		case "expanding": // a whole phrase in one character
			b.WriteString(strings.Repeat("\uFDFA", 120))
		case "many words": // "a.m." in one character, the most words there can be
			b.WriteString(strings.Repeat("\u33C2", 120))
		}
		names[i] = b.String()
	}
	return names
}

func BenchmarkFinderWorst(b *testing.B) {
	for kind, search := range map[string]string{
		"near words": "abcd abce abcf abcg abch abci abcj abck", "repeats": strings.Repeat("a", 39) + "b " + strings.Repeat("a", 38) + "b " + strings.Repeat("a", 37) + "b",
		"every character": "éa éb éc éd ée éf ég zzzz", "single letters": "é e abcd",
		"expanding": "اللم اللن اللك عليم عليك وسلن وسلك صلىك", "many words": "a m b c d e f g",
	} {
		names := worstNames(kind)
		b.Run(kind, func(b *testing.B) {
			b.ReportAllocs()
			for b.Loop() {
				f := newFinder(search)
				for _, n := range names {
					f.match(n)
				}
			}
		})
	}
}
