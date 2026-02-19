import { Controller } from "@hotwired/stimulus"
import ApexCharts from "apexcharts"

export default class extends Controller {
  static values = {
    candles: Array,
    volume: Array,
    symbol: String,
    height: { type: Number, default: 0 }
  }

  connect() {
    this.renderChart()
  }

  disconnect() {
    if (this.chart) {
      this.chart.destroy()
      this.chart = null
    }
  }

  renderChart() {
    const chartTop = this.element.getBoundingClientRect().top
    const chartHeight = this.heightValue > 0 ? this.heightValue : Math.max(300, window.innerHeight - chartTop - 50)

    const options = {
      chart: {
        type: "candlestick",
        height: chartHeight,
        id: "candles",
        toolbar: { show: true },
        zoom: { enabled: true }
      },
      title: {
        text: this.symbolValue,
        align: "left"
      },
      series: [{
        name: "candles",
        data: this.candlesValue
      }],
      xaxis: {
        type: "category",
        tickAmount: 10,
        labels: {
          rotate: -45,
          rotateAlways: false
        }
      },
      yaxis: {
        tooltip: { enabled: true },
        labels: {
          formatter: (val) => val.toFixed(2)
        }
      },
      plotOptions: {
        candlestick: {
          colors: {
            upward: "#26a69a",
            downward: "#ef5350"
          }
        }
      },
      tooltip: {
        enabled: true
      }
    }

    this.chart = new ApexCharts(this.element, options)
    this.chart.render()
  }
}
