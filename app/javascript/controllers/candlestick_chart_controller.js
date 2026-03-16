import { Controller } from "@hotwired/stimulus"
import { createChart } from "lightweight-charts"

const IST_OFFSET = 5.5 * 60 * 60 // seconds

function istDate(unixSec) {
  return new Date((unixSec + IST_OFFSET) * 1000)
}

function fmtTime(unixSec) {
  const d = istDate(unixSec)
  const hh = String(d.getUTCHours()).padStart(2, "0")
  const mm = String(d.getUTCMinutes()).padStart(2, "0")
  return `${fmtDate(unixSec)} ${hh}:${mm}`
}

function fmtDate(unixSec) {
  const d = istDate(unixSec)
  const months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
  return `${d.getUTCDate()} ${months[d.getUTCMonth()]} ${d.getUTCFullYear()}`
}

const INDICATOR_CONFIG = {
  sma9:  { label: "SMA 9",   overlay: true },
  sma20: { label: "SMA 20",  overlay: true },
  ema9:  { label: "EMA 9",   overlay: true },
  ema20: { label: "EMA 20",  overlay: true },
  bb:    { label: "BB(20)",  overlay: true },
  volume: { label: "Volume", overlay: true },
  rsi:   { label: "RSI(14)", overlay: false },
  macd:  { label: "MACD",    overlay: false },
}

export default class extends Controller {
  static targets = ["mainPane", "rsiPane", "macdPane", "indicatorBtn"]
  static values = {
    candles: Array,
    indicators: Object,
    symbol: String,
    height: { type: Number, default: 0 }
  }

  connect() {
    this.activeIndicators = new Set(["volume"])
    this.seriesMap = {}      // indicator key → series instance(s)
    this.charts = {}         // "main" | "rsi" | "macd"
    this._syncing = false
    this._buildChart()
    this._buildTooltip()
    this._syncButtonStates()

    this._resizeObserver = new ResizeObserver(() => this._onResize())
    this._resizeObserver.observe(this.element)
  }

  disconnect() {
    this._resizeObserver?.disconnect()
    Object.values(this.charts).forEach(c => c.remove())
    this.charts = {}
    this.seriesMap = {}
    this._tooltip?.remove()
  }

  toggleIndicator({ params: { indicator } }) {
    if (this.activeIndicators.has(indicator)) {
      this._removeIndicator(indicator)
      this.activeIndicators.delete(indicator)
    } else {
      this.activeIndicators.add(indicator)
      this._addIndicator(indicator)
    }
    this._syncButtonStates()
  }

  // ─── private ────────────────────────────────────────────────────────────────

  _buildChart() {
    const data = this.candlesValue
    if (!data || data.length === 0) return

    const height = this._mainHeight()

    // Determine if this is a day-interval chart (all timestamps at midnight IST)
    // A simple heuristic: if first candle's IST hour == 0 for most candles, treat as day.
    const isDay = this._isDay(data)

    const sharedTimeScale = {
      timeVisible: !isDay,
      secondsVisible: false,
      tickMarkFormatter: (t) => isDay ? fmtDate(t) : fmtTime(t),
    }

    this.charts.main = createChart(this.mainPaneTarget, {
      width: this.mainPaneTarget.clientWidth,
      height,
      layout: { background: { color: "#1a1a2e" }, textColor: "#d1d4dc" },
      grid: { vertLines: { color: "#2a2a3e" }, horzLines: { color: "#2a2a3e" } },
      crosshair: { mode: 1 },
      rightPriceScale: { borderColor: "#485c7b" },
      timeScale: { ...sharedTimeScale, borderColor: "#485c7b" },
      localization: {
        dateFormatter: fmtDate,
        timeFormatter: fmtTime,
      },
    })

    // Candlestick series
    this._candleSeries = this.charts.main.addCandlestickSeries({
      upColor: "#26a69a",
      downColor: "#ef5350",
      borderUpColor: "#26a69a",
      borderDownColor: "#ef5350",
      wickUpColor: "#26a69a",
      wickDownColor: "#ef5350",
    })
    this._candleSeries.setData(data)

    // Volume (default on)
    this._addVolume()

    // Fit content
    this.charts.main.timeScale().fitContent()
  }

  _mainHeight() {
    if (this.heightValue > 0) return this.heightValue
    const top = this.mainPaneTarget.getBoundingClientRect().top
    const available = window.innerHeight - top - 24
    return Math.max(280, Math.min(available, window.innerHeight * 0.65))
  }

  _buildTooltip() {
    // Build a lookup map: unix timestamp → candle
    this._candleMap = new Map(this.candlesValue.map(c => [c.time, c]))

    // Create tooltip element
    const tip = document.createElement("div")
    tip.style.cssText = [
      "position:absolute", "z-index:100", "display:none",
      "background:rgba(26,26,46,0.92)", "border:1px solid #485c7b",
      "border-radius:4px", "padding:6px 10px", "font-size:12px",
      "color:#d1d4dc", "pointer-events:none", "white-space:nowrap",
      "line-height:1.8"
    ].join(";")
    this.mainPaneTarget.style.position = "relative"
    this.mainPaneTarget.appendChild(tip)
    this._tooltip = tip

    const isDay = this._isDay(this.candlesValue)

    this.charts.main.subscribeCrosshairMove((param) => {
      if (!param.point || !param.time || param.point.x < 0 || param.point.y < 0) {
        tip.style.display = "none"
        return
      }

      const candle = this._candleMap.get(param.time)
      if (!candle) { tip.style.display = "none"; return }

      const color = candle.close >= candle.open ? "#26a69a" : "#ef5350"
      const timeStr = isDay ? fmtDate(candle.time) : fmtTime(candle.time)
      const vol = candle.volume >= 1e7
        ? (candle.volume / 1e7).toFixed(2) + " Cr"
        : candle.volume >= 1e5
          ? (candle.volume / 1e5).toFixed(2) + " L"
          : candle.volume.toLocaleString("en-IN")

      tip.innerHTML = [
        `<span style="color:#aaa">${timeStr}</span>`,
        `<span style="color:${color}">O</span> ${candle.open.toFixed(2)}`,
        `<span style="color:${color}">H</span> ${candle.high.toFixed(2)}`,
        `<span style="color:${color}">L</span> ${candle.low.toFixed(2)}`,
        `<span style="color:${color}">C</span> ${candle.close.toFixed(2)}`,
        `<span style="color:#aaa">Vol</span> ${vol}`,
      ].join("&nbsp;&nbsp;")

      // Position tooltip: flip left if near right edge
      const paneW = this.mainPaneTarget.clientWidth
      const tipW = Math.min(420, paneW - 20) // cap to pane width on mobile
      const left = param.point.x + 12 + tipW > paneW
        ? Math.max(0, param.point.x - tipW - 4)
        : param.point.x + 12

      tip.style.left = `${left}px`
      tip.style.top = "6px"
      tip.style.display = "block"
    })
  }

  _isDay(data) {
    // Check if candles are daily (timestamps land at midnight IST = 18:30 UTC prev day)
    const d = istDate(data[0].time)
    return d.getUTCHours() === 0 && d.getUTCMinutes() === 0
  }

  _addIndicator(key) {
    const ind = this.indicatorsValue
    switch (key) {
      case "sma9":  this._addLine("sma9",  ind.sma9,  "#2962FF", "SMA 9"); break
      case "sma20": this._addLine("sma20", ind.sma20, "#FF6D00", "SMA 20"); break
      case "ema9":  this._addLine("ema9",  ind.ema9,  "#9c27b0", "EMA 9"); break
      case "ema20": this._addLine("ema20", ind.ema20, "#00BCD4", "EMA 20"); break
      case "bb":    this._addBB(ind.bb); break
      case "volume": this._addVolume(); break
      case "rsi":   this._addRsi(ind.rsi); break
      case "macd":  this._addMacd(ind.macd); break
    }
  }

  _removeIndicator(key) {
    if (key === "rsi") {
      this._removeSubChart("rsi")
    } else if (key === "macd") {
      this._removeSubChart("macd")
    } else if (key === "bb") {
      const series = this.seriesMap.bb || []
      series.forEach(s => this.charts.main.removeSeries(s))
      delete this.seriesMap.bb
    } else {
      const s = this.seriesMap[key]
      if (s) { this.charts.main.removeSeries(s); delete this.seriesMap[key] }
    }
  }

  _addLine(key, lineData, color, title) {
    const s = this.charts.main.addLineSeries({ color, lineWidth: 1, title, priceLineVisible: false })
    s.setData(lineData)
    this.seriesMap[key] = s
  }

  _addVolume() {
    const data = this.candlesValue
    const volumeData = data.map(c => ({
      time: c.time,
      value: c.volume,
      color: c.close >= c.open ? "rgba(38,166,154,0.5)" : "rgba(239,83,80,0.5)"
    }))
    const s = this.charts.main.addHistogramSeries({
      priceFormat: { type: "volume" },
      priceScaleId: "volume",
    })
    s.setData(volumeData)
    this.charts.main.priceScale("volume").applyOptions({
      scaleMargins: { top: 0.78, bottom: 0 },
    })
    this.seriesMap.volume = s
  }

  _addBB({ upper, middle, lower }) {
    const color = "#795548"
    const opts = (title) => ({
      color, lineWidth: 1, lineStyle: 1 /* dashed */, title, priceLineVisible: false
    })
    const su = this.charts.main.addLineSeries(opts("BB Upper"))
    const sm = this.charts.main.addLineSeries({ ...opts("BB Mid"), lineStyle: 0 })
    const sl = this.charts.main.addLineSeries(opts("BB Lower"))
    su.setData(upper); sm.setData(middle); sl.setData(lower)
    this.seriesMap.bb = [su, sm, sl]
  }

  _addRsi(rsiData) {
    if (!rsiData || rsiData.length === 0) return

    this.rsiPaneTarget.style.display = "block"
    const isDay = this._isDay(this.candlesValue)

    this.charts.rsi = createChart(this.rsiPaneTarget, {
      width: this.rsiPaneTarget.clientWidth,
      height: 120,
      layout: { background: { color: "#1a1a2e" }, textColor: "#d1d4dc" },
      grid: { vertLines: { color: "#2a2a3e" }, horzLines: { color: "#2a2a3e" } },
      rightPriceScale: { borderColor: "#485c7b", scaleMargins: { top: 0.1, bottom: 0.1 } },
      timeScale: { visible: false, borderColor: "#485c7b" },
      crosshair: { mode: 1 },
      localization: { dateFormatter: fmtDate, timeFormatter: fmtTime },
    })

    const rsiSeries = this.charts.rsi.addLineSeries({ color: "#9c27b0", lineWidth: 1, priceLineVisible: false })
    rsiSeries.setData(rsiData)

    // Overbought / oversold lines
    const ob = this.charts.rsi.addLineSeries({ color: "#ef5350", lineWidth: 1, lineStyle: 1, priceLineVisible: false })
    const os = this.charts.rsi.addLineSeries({ color: "#26a69a", lineWidth: 1, lineStyle: 1, priceLineVisible: false })
    const times = rsiData.map(d => d.time)
    ob.setData(times.map(t => ({ time: t, value: 70 })))
    os.setData(times.map(t => ({ time: t, value: 30 })))

    this.seriesMap.rsi = rsiSeries
    this._syncTimeScales()
  }

  _addMacd({ macd_line: macdLine, signal_line: signalLine, histogram }) {
    if (!macdLine || macdLine.length === 0) return

    this.macdPaneTarget.style.display = "block"

    this.charts.macd = createChart(this.macdPaneTarget, {
      width: this.macdPaneTarget.clientWidth,
      height: 120,
      layout: { background: { color: "#1a1a2e" }, textColor: "#d1d4dc" },
      grid: { vertLines: { color: "#2a2a3e" }, horzLines: { color: "#2a2a3e" } },
      rightPriceScale: { borderColor: "#485c7b", scaleMargins: { top: 0.1, bottom: 0.1 } },
      timeScale: { visible: false, borderColor: "#485c7b" },
      crosshair: { mode: 1 },
      localization: { dateFormatter: fmtDate, timeFormatter: fmtTime },
    })

    const histSeries = this.charts.macd.addHistogramSeries({
      priceLineVisible: false,
      color: "#26a69a",
    })
    histSeries.setData(histogram.map(d => ({
      ...d,
      color: d.value >= 0 ? "rgba(38,166,154,0.7)" : "rgba(239,83,80,0.7)"
    })))

    const macdSeries = this.charts.macd.addLineSeries({ color: "#2962FF", lineWidth: 1, priceLineVisible: false })
    macdSeries.setData(macdLine)

    const signalSeries = this.charts.macd.addLineSeries({ color: "#FF6D00", lineWidth: 1, priceLineVisible: false })
    signalSeries.setData(signalLine)

    this.seriesMap.macd = [histSeries, macdSeries, signalSeries]
    this._syncTimeScales()
  }

  _removeSubChart(key) {
    if (this.charts[key]) {
      this.charts[key].remove()
      delete this.charts[key]
      delete this.seriesMap[key]
    }
    const paneTarget = key === "rsi" ? this.rsiPaneTarget : this.macdPaneTarget
    paneTarget.style.display = "none"
  }

  _syncTimeScales() {
    // Sync visible range: main ↔ all sub-charts
    const subKeys = ["rsi", "macd"]

    const syncFrom = (source) => {
      if (this._syncing) return
      this._syncing = true
      const range = source.timeScale().getVisibleLogicalRange()
      if (range) {
        Object.entries(this.charts).forEach(([k, c]) => {
          if (c !== source) c.timeScale().setVisibleLogicalRange(range)
        })
      }
      this._syncing = false
    }

    Object.values(this.charts).forEach(c => {
      c.timeScale().subscribeVisibleLogicalRangeChange(() => syncFrom(c))
    })
  }

  _syncButtonStates() {
    if (!this.hasIndicatorBtnTarget) return
    this.indicatorBtnTargets.forEach(btn => {
      const ind = btn.dataset.candlestickChartIndicatorParam
      if (this.activeIndicators.has(ind)) {
        btn.classList.remove("btn-outline-secondary")
        btn.classList.add("btn-secondary")
      } else {
        btn.classList.remove("btn-secondary")
        btn.classList.add("btn-outline-secondary")
      }
    })
  }

  _onResize() {
    const w = this.mainPaneTarget.clientWidth
    Object.entries(this.charts).forEach(([k, c]) => {
      const pane = k === "main" ? this.mainPaneTarget
                  : k === "rsi" ? this.rsiPaneTarget
                  : this.macdPaneTarget
      c.applyOptions({ width: pane.clientWidth })
    })
  }
}
