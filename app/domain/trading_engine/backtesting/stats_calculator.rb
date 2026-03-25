module TradingEngine
  module Backtesting
    class StatsCalculator
      ANNUALIZATION_FACTOR = 252 # trading days per year

      def self.call(trades)
        new(trades).compute
      end

      def initialize(trades)
        @trades = trades
      end

      def compute
        return empty_stats if @trades.empty?

        # Sort chronologically so drawdown reflects the actual sequence of gains
        # and losses rather than the arbitrary instrument-processing order.
        sorted_trades = @trades.sort_by { |t| t[:entry_timestamp] || Time.at(0) }

        wins = @trades.select { |t| t[:pnl].to_f > 0 }
        losses = @trades.select { |t| t[:pnl].to_f < 0 }

        total_trades = @trades.size
        win_rate = total_trades.zero? ? 0 : (wins.size.to_f / total_trades * 100).round(2)

        pnls     = sorted_trades.map { |t| t[:pnl].to_f }
        pnl_pcts = sorted_trades.map { |t| t[:pnl_percentage].to_f }

        win_pnls  = wins.map { |t| t[:pnl].to_f }
        loss_pnls = losses.map { |t| t[:pnl].to_f }

        gross_profit = win_pnls.sum
        gross_loss   = loss_pnls.sum.abs

        avg_win  = wins.empty?   ? 0 : (win_pnls.sum  / wins.size).round(4)
        avg_loss = losses.empty? ? 0 : (loss_pnls.sum / losses.size).round(4)

        max_dd     = compute_max_drawdown(pnls)
        max_dd_pct = compute_max_drawdown(pnl_pcts)

        stats = {
          total_trades: total_trades,
          winning_trades: wins.size,
          losing_trades: losses.size,
          win_rate: win_rate,
          total_pnl: pnls.sum.round(4),
          total_pnl_percentage: pnl_pcts.sum.round(4),
          avg_win: avg_win,
          avg_loss: avg_loss,
          max_win: win_pnls.max || 0,
          max_loss: loss_pnls.min || 0,
          profit_factor: gross_loss.zero? ? (gross_profit.zero? ? 0 : Float::INFINITY) : (gross_profit / gross_loss).round(4),
          max_drawdown: max_dd,
          max_drawdown_percentage: max_dd_pct,
          sharpe_ratio: compute_sharpe,
          expectancy: compute_expectancy(win_rate, avg_win, avg_loss),
          avg_trade_duration: compute_avg_duration
        }

        pnl_amounts = @trades.filter_map { |t| t[:pnl].to_f * t[:quantity] if t[:quantity] }
        stats[:total_pnl_amount] = pnl_amounts.sum.round(2) if pnl_amounts.any?

        stats
      end

      private

      def empty_stats
        {
          total_trades: 0, winning_trades: 0, losing_trades: 0, win_rate: 0,
          total_pnl: 0, total_pnl_percentage: 0,
          avg_win: 0, avg_loss: 0, max_win: 0, max_loss: 0,
          profit_factor: 0, max_drawdown: 0, max_drawdown_percentage: 0,
          sharpe_ratio: 0, expectancy: 0, avg_trade_duration: 0
        }
      end

      def compute_max_drawdown(values)
        cumulative = 0
        peak = 0
        max_dd = 0

        values.each do |v|
          cumulative += v
          peak = cumulative if cumulative > peak
          dd = peak - cumulative
          max_dd = dd if dd > max_dd
        end

        max_dd.round(4)
      end

      # Annualized Sharpe ratio computed from daily P&L returns.
      # Trades are grouped by entry date; same-day P&L percentages are summed
      # to form a daily return series, which is then annualized with √252.
      # This avoids the distortion caused by applying a daily annualization
      # factor directly to per-trade returns of varying durations.
      def compute_sharpe
        return 0 if @trades.size < 2

        by_date = Hash.new(0.0)
        @trades.each do |t|
          next unless t[:entry_timestamp]
          by_date[t[:entry_timestamp].to_date] += t[:pnl_percentage].to_f
        end

        returns = by_date.values
        return 0 if returns.size < 2

        mean     = returns.sum / returns.size
        variance = returns.sum { |r| (r - mean)**2 } / (returns.size - 1)
        stddev   = Math.sqrt(variance)
        return 0 if stddev.zero?

        ((mean / stddev) * Math.sqrt(ANNUALIZATION_FACTOR)).round(4)
      end

      def compute_expectancy(win_rate, avg_win, avg_loss)
        wr = win_rate / 100.0
        lr = 1 - wr
        ((avg_win * wr) - (avg_loss.abs * lr)).round(4)
      end

      def compute_avg_duration
        durations = @trades.filter_map do |t|
          next unless t[:entry_timestamp] && t[:exit_timestamp]
          t[:exit_timestamp] - t[:entry_timestamp]
        end
        return 0 if durations.empty?

        (durations.sum / durations.size).to_i
      end
    end
  end
end
