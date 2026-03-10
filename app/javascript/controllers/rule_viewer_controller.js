import { Controller } from "@hotwired/stimulus"
import { EditorView } from "@codemirror/view"
import { StreamLanguage } from "@codemirror/language"
import { ruby } from "@codemirror/legacy-modes/mode/ruby"
import { oneDark } from "@codemirror/theme-one-dark"

export default class extends Controller {
  connect() {
    const text = this.element.textContent.trim()
    if (!text) return

    this.element.style.display = "none"

    const container = document.createElement("div")
    container.className = "rule-editor-container rule-viewer-container"
    this.element.insertAdjacentElement("afterend", container)
    this.container = container

    this.view = new EditorView({
      doc: text,
      extensions: [
        StreamLanguage.define(ruby),
        oneDark,
        EditorView.editable.of(false),
        EditorView.lineWrapping
      ],
      parent: container
    })
  }

  disconnect() {
    if (this.view) {
      this.view.destroy()
      this.view = null
    }
    if (this.container) {
      this.container.remove()
      this.container = null
    }
    this.element.style.display = ""
  }
}
