// Package appversion holds the lowest version of the app this server works
// with, the version it recommends, and the comparison of an app's version with
// the lowest.
package appversion

import (
	"cmp"
	"regexp"
	"strconv"
)

// minimums has a row for each value Minimum ever had, oldest first. A new value
// needs a new row with its reason and who decided it; a test fails until it has
// one. Rows are never changed or removed.
var minimums = []struct{ version, reason, decided string }{
	{
		version: "0.0.1",
		reason:  "The check itself was added. No release is older.",
		decided: "The owner, on 2026-12-25.",
	},
	{
		version: "0.0.7",
		reason:  "A task can name several places: place_id and no_place are gone, and place_ids takes their place.",
		decided: "It follows from the owner's decision of 2026-12-27 that a task can have several places.",
	},
	{
		version: "0.0.10",
		reason:  "Two-step sign-in: a right password can be answered 202, and an older app cannot show the step for the code.",
		decided: "It follows from the owner's decisions of 2026-12-31 on two-step sign-in.",
	},
}

// Minimum is the lowest version of the app (MAJOR.MINOR.PATCH) this server
// works with. An older app is refused and tells its member to update it.
//
// Raise it, in the same change, when the API stops working with the apps
// already installed: an operation, a field or a value they need is removed or
// changes its meaning. Apps up to 0.0.10 also refuse a new field in a live
// message and in any other answer the contract closes with
// additionalProperties: false; later ones ignore it. Set it to the first version that works with the new
// API. The version in app/pubspec.yaml must not be lower (a test checks it),
// nor the next release tag: that server would refuse the web app built into
// it (the image build checks it). An operation that was removed answers 404 to
// an old app and not 426, so the minimum is raised in the same change that
// removes it. It stops every older app, so raise it only when there is no other
// way, and add its row to minimums.
const Minimum = "0.0.10"

// Recommended is the version of the app (MAJOR.MINOR.PATCH) this server
// recommends. An older app keeps working. On a phone or a tablet it says that an
// update is available, once for each version recommended.
//
// Raise it only once members can install that version: the server must not
// announce an app that nobody can get. It is at least Minimum and at most the
// version in app/pubspec.yaml (a test checks both).
const Recommended = "0.0.10"

// plain is three decimal numbers with dots, and nothing else: no "v", build
// number or suffix. Nine digits at most fit any int.
var plain = regexp.MustCompile(`^([0-9]{1,9})\.([0-9]{1,9})\.([0-9]{1,9})$`)

// maxLength is the length of the longest text plain accepts.
const maxLength = 3*9 + 2

// TooOld reports whether version is lower than Minimum. A text that is not a
// version is not too old: the check protects members from an app that would
// break, and is no access control, since any client can leave its version out.
func TooOld(version string) bool {
	return older(version, Minimum)
}

// older compares two versions number by number: 0.0.10 is newer than 0.0.9.
// It is false when one of them is not a version.
func older(version, than string) bool {
	a, ok := parse(version)
	b, okThan := parse(than)
	if !ok || !okThan {
		return false
	}
	return cmp.Or(cmp.Compare(a[0], b[0]), cmp.Compare(a[1], b[1]), cmp.Compare(a[2], b[2])) < 0
}

func parse(version string) ([3]int, bool) {
	var v [3]int
	if len(version) > maxLength {
		return v, false
	}
	parts := plain.FindStringSubmatch(version)
	if parts == nil {
		return v, false
	}
	for i := range v {
		n, err := strconv.Atoi(parts[i+1])
		if err != nil {
			return v, false
		}
		v[i] = n
	}
	return v, true
}
