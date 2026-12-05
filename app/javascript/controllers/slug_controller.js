import { Controller } from "@hotwired/stimulus"

// Fills the address from the company part of the owner email, or from the
// name until an email has a domain. Stops once the person edits the address.
export default class extends Controller {
  static targets = ["name", "email", "slug"]

  connect() {
    this.edited = this.slugTarget.value !== ""
  }

  derive() {
    if (this.edited) return

    this.slugTarget.value = slugify(this.company() || this.nameTarget.value)
  }

  edit() {
    this.edited = this.slugTarget.value !== ""
  }

  company() {
    const domain = this.emailTarget.value.split("@")[1] || ""
    return domain.split(".")[0]
  }
}

function slugify(text) {
  return text
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 40)
    .replace(/-+$/, "")
}
