import { Controller } from "@hotwired/stimulus"

// A modal dialog opened by a button on the page. It opens on its own when
// the page was reached with ?connect=1, as after installing the GitHub App,
// and closes when the form inside it saves.
export default class extends Controller {
  static targets = ["dialog"]
  static values = { open: Boolean }

  connect() {
    if (!this.openValue) return

    this.open()
    const url = new URL(window.location.href)
    url.searchParams.delete("connect")
    window.history.replaceState(window.history.state, "", url)
  }

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  submitted(event) {
    if (event.detail.success) this.close()
  }
}
