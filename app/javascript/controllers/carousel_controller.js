import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="carousel"
export default class extends Controller {
  static targets = ["track", "viewport"]

  connect() {
    this.index = 0
    this.slides = Array.from(this.trackTarget.querySelectorAll(".carousel-slide"))
    this.totalSlides = this.slides.length
    this.isTransitioning = false

    // Clone all slides and prepend/append for seamless infinite loop
    this.slides.forEach(slide => {
      this.trackTarget.appendChild(slide.cloneNode(true))
    })
    this.slides.forEach(slide => {
      this.trackTarget.insertBefore(slide.cloneNode(true), this.trackTarget.firstChild)
    })

    // Size slides to match viewport, then position at first real slide
    this.sizeSlides()
    this.index = this.totalSlides
    this.trackTarget.style.transition = "none"
    this.trackTarget.style.transform = `translateX(-${this.index * this.slideWidth}px)`

    this.trackTarget.addEventListener("transitionend", () => this.handleTransitionEnd())
    this.resizeObserver = new ResizeObserver(() => this.handleResize())
    this.resizeObserver.observe(this.viewportTarget)

    this.startAutoPlay()
  }

  sizeSlides() {
    this.cachedWidth = this.viewportTarget.clientWidth
    const allSlides = this.trackTarget.querySelectorAll(".carousel-slide")
    allSlides.forEach(slide => {
      slide.style.minWidth = `${this.cachedWidth}px`
      slide.style.maxWidth = `${this.cachedWidth}px`
    })
  }

  get slideWidth() {
    return this.cachedWidth
  }

  handleResize() {
    this.sizeSlides()
    this.trackTarget.style.transition = "none"
    this.trackTarget.style.transform = `translateX(-${this.index * this.slideWidth}px)`
  }

  startAutoPlay() {
    this.stopAutoPlay()
    this.interval = setInterval(() => this.next(), 3000)
  }

  stopAutoPlay() {
    if (this.interval) clearInterval(this.interval)
  }

  next() {
    if (this.isTransitioning) return
    this.isTransitioning = true
    this.index++
    this.applyTransform()
    this.startAutoPlay()
  }

  prev() {
    if (this.isTransitioning) return
    this.isTransitioning = true
    this.index--
    this.applyTransform()
    this.startAutoPlay()
  }

  applyTransform() {
    this.trackTarget.style.transition = "transform 0.6s cubic-bezier(0.25, 0.1, 0.25, 1)"
    this.trackTarget.style.transform = `translateX(-${this.index * this.slideWidth}px)`
  }

  handleTransitionEnd() {
    this.isTransitioning = false

    if (this.index >= this.totalSlides * 2) {
      this.index = this.totalSlides
      this.trackTarget.style.transition = "none"
      this.trackTarget.style.transform = `translateX(-${this.index * this.slideWidth}px)`
    }

    if (this.index < this.totalSlides) {
      this.index = this.totalSlides * 2 - 1
      this.trackTarget.style.transition = "none"
      this.trackTarget.style.transform = `translateX(-${this.index * this.slideWidth}px)`
    }
  }

  disconnect() {
    this.stopAutoPlay()
    if (this.resizeObserver) this.resizeObserver.disconnect()
  }
}
