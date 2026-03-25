import { Controller } from "@hotwired/stimulus"

const RULE_TYPE_LABELS = {
  screener: "Screener",
  entry: "Entry Rule",
  exit: "Exit Rule"
}

export default class extends Controller {
  static targets = ["dialog", "description", "ruleType", "ruleTypeLabel", "result", "resultContainer", "copyLabel", "errorMessage", "generateBtn"]
  static values = { generateUrl: String }

  open(event) {
    const ruleType = event.currentTarget.dataset.ruleType || "screener"
    this.ruleTypeTarget.value = ruleType
    this.ruleTypeLabelTarget.textContent = RULE_TYPE_LABELS[ruleType] || "Rule"
    this._reset()
    this.dialogTarget.showModal()
    this.descriptionTarget.focus()
  }

  close() {
    this.dialogTarget.close()
  }

  clickOutside(event) {
    if (event.target === this.dialogTarget) {
      this.dialogTarget.close()
    }
  }

  async generate() {
    const description = this.descriptionTarget.value.trim()
    if (!description) {
      this._showError("Please describe your strategy before generating the prompt.")
      return
    }

    this._hideError()
    this._hideResult()
    this._setGenerating(true)

    try {
      const response = await fetch(this.generateUrlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content
        },
        body: JSON.stringify({
          description: description,
          rule_type: this.ruleTypeTarget.value
        })
      })

      const data = await response.json()

      if (!response.ok) {
        this._showError(data.error || "Something went wrong. Please try again.")
        return
      }

      this.resultTarget.value = data.prompt
      this._showResult()
    } catch (_error) {
      this._showError("Network error. Please check your connection and try again.")
    } finally {
      this._setGenerating(false)
    }
  }

  async copy() {
    const text = this.resultTarget.value
    if (!text) return

    await navigator.clipboard.writeText(text)
    this.copyLabelTarget.textContent = "Copied!"
    setTimeout(() => { this.copyLabelTarget.textContent = "Copy Prompt" }, 2000)
  }

  // Private

  _reset() {
    this.descriptionTarget.value = ""
    this._hideResult()
    this._hideError()
  }

  _showResult() {
    this.resultContainerTarget.classList.remove("d-none")
  }

  _hideResult() {
    this.resultContainerTarget.classList.add("d-none")
  }

  _showError(message) {
    this.errorMessageTarget.textContent = message
    this.errorMessageTarget.classList.remove("d-none")
  }

  _hideError() {
    this.errorMessageTarget.classList.add("d-none")
    this.errorMessageTarget.textContent = ""
  }

  _setGenerating(loading) {
    if (!this.hasGenerateBtnTarget) return
    this.generateBtnTarget.disabled = loading
    this.generateBtnTarget.innerHTML = loading
      ? '<span class="spinner-border spinner-border-sm me-1" role="status"></span>Generating...'
      : '<i class="bi bi-magic me-1"></i>Generate Prompt'
  }
}
