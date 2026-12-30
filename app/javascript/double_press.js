// The second press of a double click or a double tap acts only on what the
// first one acted on. If something else lies there by then, or the same button
// now does something else, it does nothing, and nothing is shown.
//
// This is asked as a press goes down; confirm.js carries the answer to the rest
// of that press.
//
// Enter and Space press what has the focus, so the same goes for them, wherever
// that is on the page. A key held down goes on pressing, so it is asked again
// each time.
//
// TIME is the usual double click time of Windows and macOS. NEAR is in CSS
// pixels: a hand on a mouse hardly moves between two clicks, a finger does.
// Both are less than the way from one button to the middle of the next: 44
// pixels on a touch screen.
const TIME = 500
const NEAR = { mouse: 10, touch: 30, pen: 30 }
const CONTROL = "a[href], button, summary, input, select, textarea, label, [role=button], [role=option], " +
  "[data-row-link-url], [data-action*='click']:not(body)"

const MODIFIERS = ["Shift", "Control", "Alt", "Meta"]
const BUTTONS = ["button", "submit", "reset", "image", "checkbox", "radio"]

let first = null // Of a pointer: { time, x, y, things }
let firstKey = null // { time, key, thing }

// Whoever has typed something since is not double clicking.
window.addEventListener("beforeinput", () => { first = null }, true)

// A page loaded in full starts without this memory: shared/_press_script reads it.
window.addEventListener("pagehide", () => {
  const time = Math.max(first?.things[0].control ? first.time : 0, firstKey?.thing.control ? firstKey.time : 0)
  if (!time) return
  try { window.sessionStorage.setItem("rapport:pressed", Math.round(performance.timeOrigin + time)) } catch {}
})

export function isStrayPress(event) {
  return event.type === "keydown" ? isStrayKey(event) : isStrayPointer(event)
}

function isStrayKey({ key, repeat, timeStamp: time, target }) {
  if (key !== "Enter" && key !== " ") {
    if (!MODIFIERS.includes(key)) firstKey = null // Whoever pressed Tab chose what has the focus.
    return false
  }
  const thing = thingAt(target)
  if (key === " " && thing.control?.matches("input, textarea") && !BUTTONS.includes(thing.control.type)) return false // Typed.

  // One held down since before this page was loaded has no first.
  const again = firstKey ? firstKey.key === key && (repeat || time - firstKey.time < TIME) : repeat
  if (again && !(firstKey && same(thing)(firstKey.thing))) {
    if (firstKey) firstKey.time = time
    return true
  }
  firstKey = { time, key, thing }
  return false
}

function isStrayPointer(event) {
  firstKey = null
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
