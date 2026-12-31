// The second press of a double click or a double tap acts only on what the
// first one acted on. If something else lies there by then, or the same button
// now does something else, it does nothing, and nothing is shown.
//
// This is asked once, as a press goes down; confirm.js carries the answer to
// the rest of that press.
//
// TIME is the usual double click time of Windows and macOS. NEAR is in CSS
// pixels: a hand on a mouse hardly moves between two clicks, a finger does.
// Both are less than the way from one button to the middle of the next: 44
// pixels on a touch screen.
const TIME = 500
const NEAR = { mouse: 10, touch: 30, pen: 30 }
const CONTROL = "a[href], button, summary, input, select, textarea, label, [role=button], [role=option], " +
  "[data-row-link-url], [data-action*='click']:not(body)"

let first = null // { time, x, y, things }

// Whoever has typed something since is not double clicking.
window.addEventListener("beforeinput", () => { first = null }, true)

// A page loaded in full starts without this memory: shared/_press_script reads it.
// The time is one by the computer's clock, reckoned now: the page's own clock,
// and so performance.timeOrigin, falls behind while the computer sleeps.
window.addEventListener("pagehide", () => {
  if (!first?.things[0].control) return
  try { window.sessionStorage.setItem("rapport:pressed", Math.round(Date.now() - performance.now() + first.time)) } catch {}
})

export function isStrayPress(event) {
  if (event.button !== 0 || !event.isPrimary) return false

  const { timeStamp: time, clientX: x, clientY: y } = event
  const near = NEAR[event.pointerType] ?? NEAR.mouse
  const thing = thingAt(event.target)
  if (first && time - first.time < TIME && Math.hypot(x - first.x, y - first.y) <= near && !first.things.some(same(thing))) {
    first.time = time // A third press is no more meant than the second.
    return true
  }
  // A press beside a button did nothing, so the next may well be on the button,
  // if that was there already.
  first = { time, x, y, things: thing.control ? [ thing ] : [ thing, ...around(x, y, near) ] }
  return false
}

// A page redrawn has new elements: a button in it that looks the same is another.
function same(thing) {
  return (other) => other.control === thing.control && other.does === thing.does
}

function thingAt(element) {
  const found = element instanceof Element ? element.closest(CONTROL) : null
  const control = found instanceof HTMLLabelElement ? found.control || found : found
  return { control, does: control && whatItDoes(control) }
}

function whatItDoes(control) {
  const { form } = control
  return [ control.getAttribute("href"), control.dataset.rowLinkUrl, control.getAttribute("formaction"),
    form?.getAttribute("action"), form?.querySelector("input[name=_method]")?.value ].join(" ")
}

function around(x, y, near) {
  const things = []
  for (const distance of [ near / 2, near ]) {
    for (let angle = 0; angle < 2 * Math.PI; angle += Math.PI / 4) {
      things.push(thingAt(document.elementFromPoint(x + distance * Math.cos(angle), y + distance * Math.sin(angle))))
    }
  }
  return things
}
