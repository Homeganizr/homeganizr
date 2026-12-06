/** Loads the page again. Its own module so that a test can stand in for it (a browser's reload cannot be observed). */
export function reloadPage(): void {
  window.location.reload();
}
