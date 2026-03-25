import { Controller } from "@hotwired/stimulus"

const MONACO_VS = "https://cdn.jsdelivr.net/npm/monaco-editor@0.52.2/min/vs"

// Module-level singletons — shared across all controller instances
let monacoLoadPromise = null
let amdRequire = null
let completionProviderRegistered = false
let indicatorSuggestions = null

function loadMonaco() {
  if (monacoLoadPromise) return monacoLoadPromise

  monacoLoadPromise = new Promise((resolve, reject) => {
    if (window.monaco) { resolve(); return }

    // Snapshot window.require BEFORE injecting loader so we can restore it
    // afterwards and avoid breaking AdminLTE / ApexCharts (UMD/AMD conflict).
    const previousRequire = window.require

    const script = document.createElement("script")
    script.src = `${MONACO_VS}/loader.min.js`
    script.onload = () => {
      amdRequire = window.require          // capture Monaco's AMD require
      window.require = previousRequire     // restore original (may be undefined)

      amdRequire.config({ paths: { vs: MONACO_VS } })
      amdRequire(["vs/editor/editor.main"], () => resolve(), reject)
    }
    script.onerror = reject
    document.head.appendChild(script)
  })

  return monacoLoadPromise
}

export default class extends Controller {
  static targets = ["editor", "textarea"]
  static values = { validationUrl: String, readonly: Boolean, suggestions: Array, ruleType: String }

  connect() {
    this.isConnected = true
    this.debounceTimer = null
    this.observer = null
    this.editor = null

    loadMonaco().then(() => {
      if (!this.isConnected) return
      this._createEditor()
      this._registerCompletionProvider()
      this._setupThemeObserver()
    })
  }

  disconnect() {
    this.isConnected = false

    if (this.debounceTimer) {
      clearTimeout(this.debounceTimer)
      this.debounceTimer = null
    }

    if (this.observer) {
      this.observer.disconnect()
      this.observer = null
    }

    if (this.editor) {
      this.editor.dispose()
      this.editor = null
    }
  }

  _createEditor() {
    const readonly = this.readonlyValue

    this.editor = monaco.editor.create(this.editorTarget, {
      value: this.hasTextareaTarget ? (this.textareaTarget.value || "") : (this.editorTarget.dataset.value || ""),
      language: "ruby",
      theme: this._currentTheme(),
      minimap: { enabled: false },
      scrollBeyondLastLine: false,
      lineNumbers: "on",
      automaticLayout: true,
      fontSize: 14,
      wordWrap: "on",
      readOnly: readonly,
      domReadOnly: readonly,
      padding: { top: 8, bottom: 8 }
    })

    if (!readonly) {
      this.editor.onDidChangeModelContent(() => {
        this.textareaTarget.value = this.editor.getValue()
        this._scheduleValidation()
      })
    }
  }

  _registerCompletionProvider() {
    // Capture suggestions from the first instance that has them (module-level, shared)
    if (!indicatorSuggestions && this.hasSuggestionsValue) {
      indicatorSuggestions = this.suggestionsValue
    }

    if (completionProviderRegistered) return
    completionProviderRegistered = true

    monaco.languages.registerCompletionItemProvider("ruby", {
      provideCompletionItems: (model, position) => {
        const word = model.getWordUntilPosition(position)
        const range = {
          startLineNumber: position.lineNumber,
          endLineNumber: position.lineNumber,
          startColumn: word.startColumn,
          endColumn: word.endColumn
        }

        const suggestions = (indicatorSuggestions || []).map(s => ({
          label: s.label,
          kind: monaco.languages.CompletionItemKind.Function,
          insertText: s.snippet,
          insertTextRules: monaco.languages.CompletionItemInsertTextRule.InsertAsSnippet,
          documentation: s.documentation,
          range
        }))

        return { suggestions }
      }
    })
  }

  _setupThemeObserver() {
    this.observer = new MutationObserver(() => {
      if (!this.isConnected || !this.editor) return
      monaco.editor.setTheme(this._currentTheme())
    })
    this.observer.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-bs-theme"]
    })
  }

  _currentTheme() {
    return document.documentElement.dataset.bsTheme === "dark" ? "vs-dark" : "vs"
  }

  _scheduleValidation() {
    if (this.debounceTimer) clearTimeout(this.debounceTimer)
    if (!this.validationUrlValue) return
    this.debounceTimer = setTimeout(() => this._validate(), 500)
  }

  async _validate() {
    if (!this.isConnected || !this.editor) return

    const rule = this.editor.getValue().trim()
    const model = this.editor.getModel()

    if (!rule) {
      monaco.editor.setModelMarkers(model, "rule-validator", [])
      return
    }

    try {
      const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content
      const response = await fetch(this.validationUrlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": csrfToken || ""
        },
        body: JSON.stringify({ rule, rule_type: this.ruleTypeValue })
      })

      if (response.ok) {
        monaco.editor.setModelMarkers(model, "rule-validator", [])
      } else {
        const data = await response.json()
        monaco.editor.setModelMarkers(model, "rule-validator", [
          {
            startLineNumber: 1,
            startColumn: 1,
            endLineNumber: 365, // cover entire editor since we don't have line-specific info
            endColumn: model.getLineMaxColumn(1),
            message: data.error || "Invalid rule",
            severity: monaco.MarkerSeverity.Error
          }
        ])
      }
    } catch (_e) {
      // Network error — leave markers as-is
    }
  }
}
