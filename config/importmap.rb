# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
pin "overlayscrollbars", to: "overlayscrollbars.min.js"
pin "adminlte", to: "adminlte.js"
pin "apexcharts", to: "https://cdn.jsdelivr.net/npm/apexcharts@3.54.1/dist/apexcharts.esm.js"
