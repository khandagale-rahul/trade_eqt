module Backtests
  # Computes summary statistics for a completed backtest from its trade records.
  class SummaryCalculator
    def self.call(backtest:)
      new(backtest).calculate
    end

    def initialize(backtest)
      @backtest = backtest
      @trades   = backtest.trades.order(:entry_timestamp)
    end

    def calculate
      return { total_trades: 0 } if @trades.none?

      pnls    = @trades.pluck(:pnl).map(&:to_f)
      winners = pnls.select { |p| p > 0 }
      losers  = pnls.select { |p| p < 0 }

      {
        total_trades:            pnls.length,
        winning_trades:          winners.length,
        losing_trades:           losers.length,
        win_rate:                percentage(winners.length, pnls.length),
        total_pnl:               pnls.sum.round(2),
        average_pnl_per_trade:   (pnls.sum / pnls.length).round(2),
        average_win:             average(winners),
        average_loss:            average(losers),
        profit_factor:           profit_factor(winners, losers),
        max_consecutive_wins:    max_consecutive(pnls, :positive),
        max_consecutive_losses:  max_consecutive(pnls, :negative),
        max_drawdown:            max_drawdown(pnls),
        max_drawdown_percentage: max_drawdown_percentage,
        sharpe_ratio:            sharpe_ratio(pnls),
        expectancy:              expectancy(winners, losers, pnls.length)
      }
    end

    private

    def percentage(numerator, denominator)
      return 0.0 if denominator.zero?
      (numerator.to_f / denominator * 100).round(2)
    end

    def average(values)
      return 0.0 if values.empty?
      (values.sum / values.length).round(2)
    end

    def profit_factor(winners, losers)
      return nil if losers.empty?
      return "∞" if winners.any? && losers.empty?
      (winners.sum / losers.sum.abs).round(4)
    end

    def max_consecutive(pnls, direction)
      max = 0
      current = 0
      pnls.each do |p|
        match = direction == :positive ? p > 0 : p < 0
        if match
          current += 1
          max = current if current > max
        else
          current = 0
        end
      end
      max
    end

    # Peak-to-trough drawdown on cumulative PnL curve (absolute value).
    def max_drawdown(pnls)
      peak = 0
      cumulative = 0
      max_dd = 0

      pnls.each do |p|
        cumulative += p
        peak = cumulative if cumulative > peak
        dd = peak - cumulative
        max_dd = dd if dd > max_dd
      end

      (-max_dd).round(2)
    end

    # Peak-to-trough drawdown on cumulative percentage returns curve.
    def max_drawdown_percentage
      pct_pnls = @trades.pluck(:pnl_percentage).map(&:to_f)
      return 0.0 if pct_pnls.empty?

      peak = 0
      cumulative = 0
      max_dd = 0

      pct_pnls.each do |p|
        cumulative += p
        peak = cumulative if cumulative > peak
        dd = peak - cumulative
        max_dd = dd if dd > max_dd
      end

      (-max_dd).round(4)
    end

    # Simplified Sharpe: (mean PnL / std PnL) * sqrt(252).
    # Returns nil if fewer than 30 trades (insufficient sample size).
    def sharpe_ratio(pnls)
      return nil if pnls.length < 30

      mean = pnls.sum.to_f / pnls.length
      variance = pnls.sum { |p| (p - mean)**2 } / pnls.length
      std = Math.sqrt(variance)
      return nil if std.zero?

      ((mean / std) * Math.sqrt(252)).round(4)
    end

    # Expectancy: (win_rate * avg_win) + (loss_rate * avg_loss)
    # Represents the average expected profit per trade.
    def expectancy(winners, losers, total)
      return 0.0 if total.zero?

      win_rate  = winners.length.to_f / total
      loss_rate = losers.length.to_f  / total
      avg_win   = winners.empty? ? 0.0 : winners.sum / winners.length
      avg_loss  = losers.empty?  ? 0.0 : losers.sum  / losers.length

      ((win_rate * avg_win) + (loss_rate * avg_loss)).round(2)
    end
  end
end
