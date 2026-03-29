// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"
import "overlayscrollbars"
import "adminlte"

// Re-initialize AdminLTE components after Turbo navigation.
// AdminLTE binds event listeners on DOMContentLoaded which only fires on full
// page loads. Turbo Drive replaces the <body> without that event, so listeners
// are lost. This re-binds them after every Turbo visit.
//
// On a hard reload, AdminLTE already handles initialization via DOMContentLoaded.
// We skip the first turbo:load (which fires on initial page load) to avoid
// double-binding click handlers — two toggle calls would cancel each other out.
let adminlteInitialLoad = true

// Restore sidebar collapsed state before Turbo replaces the body to avoid flash
function restoreSidebarState() {
  if (localStorage.getItem("sidebar-collapsed") === "true") {
    document.body.classList.add("sidebar-collapse")
    document.body.classList.remove("sidebar-open")
  }
}

document.addEventListener("turbo:before-render", (event) => {
  if (localStorage.getItem("sidebar-collapsed") === "true") {
    event.detail.newBody.classList.add("sidebar-collapse")
    event.detail.newBody.classList.remove("sidebar-open")
  }
})

document.addEventListener("turbo:load", () => {
  restoreSidebarState()

  // Initialize Flatpickr on all date inputs with dd/mm/yyyy format
  const isDark = document.documentElement.getAttribute("data-bs-theme") === "dark"
  const darkThemeLink = document.getElementById("flatpickr-dark-theme")
  if (darkThemeLink) darkThemeLink.disabled = !isDark

  document.querySelectorAll('input.flatpickr').forEach(input => {
    if (input._flatpickr) return
    flatpickr(input, {
      dateFormat: "Y-m-d",
      altInput: true,
      altFormat: "d/m/Y",
      allowInput: true
    })
  })

  // Persist sidebar state on toggle — runs on every load (including initial)
  // so it catches both AdminLTE's own handlers and our re-bound ones.
  document.querySelectorAll('[data-lte-toggle="sidebar"]').forEach(btn => {
    btn.addEventListener("click", () => {
      // Defer to next tick so the toggle completes before we read the class
      requestAnimationFrame(() => {
        const isCollapsed = document.body.classList.contains("sidebar-collapse")
        localStorage.setItem("sidebar-collapsed", isCollapsed)
      })
    })
  })

  if (adminlteInitialLoad) {
    adminlteInitialLoad = false
    return
  }
  const { PushMenu, Treeview, FullScreen } = window.adminlte

  // Sidebar toggle
  const sidebar = document.querySelector(".app-sidebar")
  if (sidebar) {
    const pushMenu = new PushMenu(sidebar, { sidebarBreakpoint: 992 })
    pushMenu.init()

    document.querySelectorAll('[data-lte-toggle="sidebar"]').forEach(btn => {
      btn.addEventListener("click", (event) => {
        event.preventDefault()
        const pm = new PushMenu(btn, { sidebarBreakpoint: 992 })
        pm.toggle()
      })
    })

    // Turbo replaces the body on navigation, wiping out the sidebar-overlay div
    // that AdminLTE creates on DOMContentLoaded. Recreate it so that tapping
    // outside the sidebar on mobile closes it.
    const appWrapper = document.querySelector(".app-wrapper")
    if (appWrapper && !appWrapper.querySelector(".sidebar-overlay")) {
      const overlay = document.createElement("div")
      overlay.className = "sidebar-overlay"
      appWrapper.append(overlay)

      let touchMoved = false
      overlay.addEventListener("touchstart", () => { touchMoved = false }, { passive: true })
      overlay.addEventListener("touchmove", () => { touchMoved = true }, { passive: true })
      overlay.addEventListener("touchend", (event) => {
        if (!touchMoved) {
          event.preventDefault()
          new PushMenu(overlay, { sidebarBreakpoint: 992 }).collapse()
        }
        touchMoved = false
      }, { passive: false })
      overlay.addEventListener("click", (event) => {
        event.preventDefault()
        new PushMenu(overlay, { sidebarBreakpoint: 992 }).collapse()
      })
    }
  }

  // Treeview (sidebar dropdowns)
  document.querySelectorAll('[data-lte-toggle="treeview"]').forEach(toggle => {
    toggle.addEventListener("click", (event) => {
      const target = event.target
      const navItem = target.closest(".nav-item")
      const navLink = target.closest(".nav-link")

      if (target?.getAttribute("href") === "#" || navLink?.getAttribute("href") === "#") {
        event.preventDefault()
      }

      if (navItem) {
        const accordionAttr = toggle.dataset.accordion
        const config = {
          accordion: accordionAttr === undefined ? true : accordionAttr === "true",
          animationSpeed: 300
        }
        const treeview = new Treeview(navItem, config)
        treeview.toggle()
      }
    })
  })

  // Fullscreen toggle
  document.querySelectorAll('[data-lte-toggle="fullscreen"]').forEach(btn => {
    btn.addEventListener("click", (event) => {
      event.preventDefault()
      const button = event.target.closest('[data-lte-toggle="fullscreen"]')
      if (button) {
        const fs = new FullScreen(button, undefined)
        fs.toggleFullScreen()
      }
    })
  })
})
