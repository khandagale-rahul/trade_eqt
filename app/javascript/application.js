// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"
import "overlayscrollbars"
import "adminlte"

// Re-initialize AdminLTE components after Turbo navigation.
// AdminLTE binds event listeners on DOMContentLoaded which only fires on full
// page loads. Turbo Drive replaces the <body> without that event, so listeners
// are lost. This re-binds them after every Turbo visit.
document.addEventListener("turbo:load", () => {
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
