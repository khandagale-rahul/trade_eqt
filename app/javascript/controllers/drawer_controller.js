import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="drawer"
// Opens a slide-in panel from the right side of the screen.
// Content is lazy-loaded via Turbo Frame on first open.
//
// Usage:
//   <div data-controller="drawer" data-drawer-url-value="/orders/1/log">
//     <button data-action="drawer#open">Open</button>
//     <dialog data-drawer-target="dialog" ...>
//       <turbo-frame data-drawer-target="frame" ...></turbo-frame>
//     </dialog>
//   </div>
export default class extends Controller {
  static targets = ["dialog", "frame"]
  static values  = { url: String }

  open() {
    if (this.hasFrameTarget && this.urlValue && !this.frameTarget.src) {
      this.frameTarget.src = this.urlValue
    }
    this.dialogTarget.showModal()
    document.body.style.overflow = "hidden"
  }

  close() {
    this.dialogTarget.close()
    document.body.style.overflow = ""
  }

  clickOutside(event) {
    const rect = this.dialogTarget.getBoundingClientRect()
    const clickedInside =
      rect.left   <= event.clientX && event.clientX <= rect.right &&
      rect.top    <= event.clientY && event.clientY <= rect.bottom

    if (!clickedInside) this.close()
  }
}
