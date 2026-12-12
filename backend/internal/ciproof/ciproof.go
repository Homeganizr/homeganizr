// TEMPORARY: deliberately broken, to show the ci check red. Reverted in the next commit.
package ciproof

// Broken declares a local variable that is never used, so it does not compile.
func Broken() {
	unused := 1
}
