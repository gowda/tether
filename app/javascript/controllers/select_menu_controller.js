import { Controller } from "@hotwired/stimulus"

// A single-choice menu like GitHub's label and reviewer pickers: a button opens
// a panel with a filter box and a list; choosing an item fills a hidden input.
export default class extends Controller {
  static targets = ["input", "button", "label", "panel", "filter", "option", "empty"]

  connect() {
    this.outside = (event) => { if (!this.element.contains(event.target)) this.close() }
    document.addEventListener("click", this.outside)
  }

  disconnect() {
    document.removeEventListener("click", this.outside)
  }

  toggle() {
    this.panelTarget.hidden ? this.open() : this.close()
  }

  open() {
    this.panelTarget.hidden = false
    this.buttonTarget.setAttribute("aria-expanded", "true")
    this.filterTarget.value = ""
    this.filter()
    this.activate(this.optionTargets.find((o) => o.getAttribute("aria-selected") === "true") || this.visible()[0])
    this.filterTarget.focus()
  }

  close() {
    if (this.panelTarget.hidden) return
    this.panelTarget.hidden = true
    this.buttonTarget.setAttribute("aria-expanded", "false")
  }

  filter() {
    const query = this.filterTarget.value.trim().toLowerCase()
    this.optionTargets.forEach((o) => { o.hidden = !o.dataset.value.toLowerCase().includes(query) })
    this.emptyTarget.hidden = this.visible().length > 0
    if (!this.active || this.active.hidden) this.activate(this.visible()[0])
  }

  navigate(event) {
    if (this.panelTarget.hidden) {
      if (event.key === "ArrowDown" && event.target === this.buttonTarget) {
        event.preventDefault()
        this.open()
      }
      return
    }
    const options = this.visible()
    const index = options.indexOf(this.active)
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      const step = event.key === "ArrowDown" ? 1 : -1
      this.activate(options[(index + step + options.length) % options.length])
    } else if (event.key === "Enter") {
      event.preventDefault()
      if (this.active && !this.active.hidden) this.select(this.active)
    } else if (event.key === "Escape") {
      event.preventDefault()
      event.stopPropagation()
      this.close()
      this.buttonTarget.focus()
    }
  }

  choose(event) {
    this.select(event.currentTarget)
  }

  hover(event) {
    this.activate(event.currentTarget)
  }

  select(option) {
    this.optionTargets.forEach((o) => o.setAttribute("aria-selected", o === option ? "true" : "false"))
    this.inputTarget.value = option.dataset.value
    this.labelTarget.textContent = option.dataset.value
    this.close()
    this.buttonTarget.focus()
  }

  activate(option) {
    this.optionTargets.forEach((o) => o.classList.toggle("active", o === option))
    this.active = option
    if (option) {
      this.filterTarget.setAttribute("aria-activedescendant", option.id)
      option.scrollIntoView({ block: "nearest" })
    }
  }

  visible() {
    return this.optionTargets.filter((o) => !o.hidden)
  }
}
