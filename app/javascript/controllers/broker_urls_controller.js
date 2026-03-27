import { Controller } from "@hotwired/stimulus"

const BROKER_PORTALS = {
  zerodha: {
    url: "https://developers.kite.trade/create",
    label: "Kite Connect Developer Portal",
    profileUrl: "https://developers.kite.trade/profile"
  }
}

export default class extends Controller {
  static targets = ["brokerSelect", "redirectUrl", "postbackUrl", "portalLink", "portalSection", "profileLink"]
  static values = { hostUrl: String, userPublicUid: String, ipAddress: String }

  connect() {
    this.updateUrls()
  }

  updateUrls() {
    const broker = this.brokerSelectTarget.value
    if (broker) {
      this.redirectUrlTarget.textContent = `${this.hostUrlValue}/${broker}/oauth/callback`
      this.postbackUrlTarget.textContent = `${this.hostUrlValue}/${broker}/postback/${this.userPublicUidValue}`
      this.#showPortal(broker)
    } else {
      this.redirectUrlTarget.textContent = ""
      this.postbackUrlTarget.textContent = ""
      this.#hidePortal()
    }
  }

  #showPortal(broker) {
    const portal = BROKER_PORTALS[broker]
    if (!portal || !this.hasPortalSectionTarget) return
    this.portalLinkTarget.href = portal.url
    this.portalLinkTarget.textContent = portal.label
    if (this.hasProfileLinkTarget) this.profileLinkTarget.href = portal.profileUrl
    this.portalSectionTargets.forEach(el => el.classList.remove("d-none"))
  }

  #hidePortal() {
    this.portalSectionTargets.forEach(el => el.classList.add("d-none"))
  }

  copy(event) {
    const targetName = event.currentTarget.dataset.brokerUrlsCopyTarget
    const el = this.targets.find(targetName)
    if (el && el.textContent.trim()) {
      navigator.clipboard.writeText(el.textContent.trim())
      const icon = event.currentTarget.querySelector("i")
      icon.classList.replace("bi-clipboard", "bi-clipboard-check")
      setTimeout(() => icon.classList.replace("bi-clipboard-check", "bi-clipboard"), 1500)
    }
  }
}
