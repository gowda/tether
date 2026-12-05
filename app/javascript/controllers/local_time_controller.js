import { Controller } from "@hotwired/stimulus"

// Shows the exact time of a <time datetime> in the reader's time zone on hover.
export default class extends Controller {
  connect() {
    const time = new Date(this.element.getAttribute("datetime"))
    if (isNaN(time)) return

    this.element.title = time.toLocaleString(undefined, {
      weekday: "short", day: "numeric", month: "short", year: "numeric",
      hour: "numeric", minute: "2-digit", second: "2-digit", timeZoneName: "short"
    })
  }
}
