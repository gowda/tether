import { Controller } from "@hotwired/stimulus"

// "Copied" stays until the block leaves the view or the window loses focus.
export default class extends Controller {
  static targets = ["source", "button", "label"]

  connect() {
    this.reset = this.reset.bind(this)
    this.observer = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) this.reset()
    })
    this.observer.observe(this.element)
    window.addEventListener("blur", this.reset)
  }

  disconnect() {
    this.observer.disconnect()
    window.removeEventListener("blur", this.reset)
  }

  async copy() {
    await navigator.clipboard.writeText(this.sourceTarget.textContent)
    this.buttonTarget.classList.add("copied")
    this.labelTarget.textContent = "Copied"
  }

  reset() {
    this.buttonTarget.classList.remove("copied")
    this.labelTarget.textContent = "Copy"
  }
}
