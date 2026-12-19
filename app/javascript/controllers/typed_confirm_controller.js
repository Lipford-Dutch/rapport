import { Controller } from "@hotwired/stimulus"

// Enables a destructive submit button only when the owner's typed input
// matches the expected confirmation phrase (trimmed, case-insensitive).
// Server-side validation always enforces the same check.
export default class extends Controller {
  static targets = [ "input", "submit" ]
  static values = { expected: String }

  connect() {
    this.check()
  }

  check() {
    const typed = this.inputTarget.value.trim().toLowerCase()
    const expected = this.expectedValue.trim().toLowerCase()
    this.submitTarget.disabled = expected.length === 0 || typed !== expected
  }
}
