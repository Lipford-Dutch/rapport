// A Turbo frame shows the answer to what was asked for last. An answer to
// anything before it, however late, is dropped.
//
// Turbo means to do this itself, but in 8.0.23 it leaves a load running that
// began while the one before was being drawn, or that a hover had begun, or
// when a form in the frame is sent. So each request into a frame ends the load
// before it here, except a form that saves: that is never cut off.
//
// To recheck when Turbo changes: its main branch, seen at 5fef20d in December
// 2026, ends the first kind. Without this file test/system/frame_loads_test.rb
// says which are left.
const loads = new WeakMap() // frame => ends its load
const emptied = new WeakSet()

function endLoad(frame) {
  loads.get(frame)?.()
  loads.delete(frame)
}

// Empties a frame, and leaves it empty until something else is asked for: also
// if an answer is there already and about to be drawn.
export function emptyFrame(frame) {
  endLoad(frame)
  emptied.add(frame)
  frame.removeAttribute("src")
  frame.replaceChildren()
}

document.addEventListener("turbo:before-fetch-request", ({ target, detail: { fetchOptions, fetchRequest } }) => {
  const { headers, method, signal } = fetchOptions
  const frame = document.getElementById(headers["Turbo-Frame"])
  if (!frame || headers["X-Sec-Purpose"] === "prefetch") return

  endLoad(frame)
  emptied.delete(frame)
  if (method !== "GET") {
    // A Cancel requested while saving may still be carrying the old value.
    target.addEventListener("turbo:submit-end", ({ detail }) => {
      if (detail.success) endLoad(frame)
    }, { once: true })
    return
  }

  const load = new AbortController()
  signal.addEventListener("abort", () => load.abort(signal.reason), { once: true })
  fetchOptions.signal = load.signal
  loads.set(frame, () => {
    load.abort()
    fetchRequest?.cancel() // What the hover began.
  })
})

document.addEventListener("turbo:before-frame-render", ({ target, detail }) => {
  const { render } = detail
  detail.render = (frame, answer) => { if (!emptied.has(target)) render(frame, answer) }
})

// Several answers can already be waiting on the same draw when the preview closes.
document.addEventListener("turbo:frame-load", ({ target }) => {
  if (emptied.has(target)) target.replaceChildren()
})
