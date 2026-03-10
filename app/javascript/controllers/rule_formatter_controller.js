import { Controller } from "@hotwired/stimulus"
import {
  EditorView, keymap, lineNumbers,
  highlightActiveLine, drawSelection, highlightSpecialChars
} from "@codemirror/view"
import { defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands"
import { StreamLanguage } from "@codemirror/language"
import { ruby } from "@codemirror/legacy-modes/mode/ruby"
import { oneDark } from "@codemirror/theme-one-dark"

const formatRule = (value) => {
  if (!value.trim()) return value
  return value.trim().replace(/ (&&|\|\|) /g, " $1\n")
}

export default class extends Controller {
  connect() {
    this.element.style.display = "none"

    const container = document.createElement("div")
    container.className = "rule-editor-container"
    this.element.insertAdjacentElement("afterend", container)
    this.container = container

    this.buildEditor()
  }

  buildEditor(doc) {
    const initialDoc = doc !== undefined ? doc : formatRule(this.element.value)
    if (doc === undefined) this.element.value = initialDoc

    this.view = new EditorView({
      doc: initialDoc,
      extensions: [
        history(),
        lineNumbers(),
        highlightActiveLine(),
        highlightSpecialChars(),
        drawSelection(),
        keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
        StreamLanguage.define(ruby),
        oneDark,
        EditorView.lineWrapping,
        EditorView.updateListener.of((update) => {
          if (update.docChanged) {
            this.element.value = update.state.doc.toString()
          }
        }),
        EditorView.domEventHandlers({
          blur: (_event, view) => {
            const current = view.state.doc.toString()
            const formatted = formatRule(current)
            if (formatted !== current) {
              view.dispatch({
                changes: { from: 0, to: view.state.doc.length, insert: formatted }
              })
            }
          }
        })
      ],
      parent: this.container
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
