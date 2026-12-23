// Marks the numbers that count something broken, for custom.css to color: Homepage
// shows every number the same.
const counts = ["down", "stopped"];
function mark() {
  for (const block of document.querySelectorAll(".service-block")) {
    const label = block.querySelector(".service-block-label")?.textContent.trim().toLowerCase();
    if (!counts.includes(label)) continue;
    const value = parseInt(block.querySelector(".service-block-value")?.textContent, 10);
    const state = value > 0 ? "bad" : "none";
    if (block.dataset.state !== state) block.dataset.state = state;
  }
}
new MutationObserver(mark).observe(document.body, { childList: true, subtree: true, characterData: true });
mark();
