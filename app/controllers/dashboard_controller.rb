class DashboardController < ApplicationController
  CHART_STRATEGY_LIMIT = 8
  VALID_MODES = %w[live simulation].freeze

  def index
    @mode = params[:mode].presence.then { |m| VALID_MODES.include?(m) ? m : "live" }

    @api_configurations = current_user.api_configurations.order(created_at: :desc)

    @active_strategies = current_user.strategies
      .where(status: @mode)
      .includes(todays_execution: { entry_orders: [ :charge, { child_orders: :charge } ] })
      .order(:name)

    @today_orders = current_user.orders
      .today
      .where(parent_order_id: nil)
      .joins(:strategy)
      .where(strategies: { status: @mode })
      .then { |rel| @mode == "live" ? rel.where.not(broker_order_id: nil) : rel.where(broker_order_id: nil) }
      .includes(:charge, :parent_order, child_orders: :charge)
      .order(created_at: :desc)

    @stats      = compute_stats
    @chart_data = build_chart_data
  end

  private

  def mode_entries_for(strategy)
    orders = strategy.todays_execution&.entry_orders&.to_a || []
    if @mode == "live"
      orders.select { |o| o.broker_order_id.present? }
    else
      orders.select { |o| o.broker_order_id.nil? }
    end
  end

  def compute_stats
    entries  = @today_orders.size
    open_pos = @today_orders.count do |o|
      filled = o.completed? || (o.cancelled? && o.filled_quantity.to_i > 0)
      if filled
        exit_filled = o.child_orders.select(&:completed?).sum { |c| c.filled_quantity.to_i }
        exit_filled < o.filled_quantity.to_i
      else
        false
      end
    end
    net_pnl = @today_orders.sum do |o|
      next 0 unless o.child_orders.any?(&:completed?)
      o.net_pnl || o.realized_pnl || 0
    end
    { strategies_count: @active_strategies.size, entries:, open_pos:, net_pnl: }
  end

  def build_chart_data
    {
      strategy_pnl:  build_strategy_pnl_chart,
      order_status:  build_order_status_chart,
      orders_funnel: build_orders_funnel_chart,
      intraday_pnl:  build_intraday_pnl_chart
    }
  end

  def build_strategy_pnl_chart
    rows = @active_strategies.map do |s|
      entries = mode_entries_for(s)
      pnl = entries.sum { |o| o.child_orders.any?(&:completed?) ? (o.net_pnl || o.realized_pnl || 0) : 0 }
      { name: s.name.truncate(20), pnl: pnl.round(2) }
    end
    rows = rows.sort_by { |r| -r[:pnl].abs }.first(CHART_STRATEGY_LIMIT)
    {
      labels: rows.map { |r| r[:name] },
      datasets: [ {
        label: "Net P&L (₹)",
        data: rows.map { |r| r[:pnl] },
        backgroundColor: rows.map { |r| r[:pnl] >= 0 ? "rgba(40,167,69,0.7)" : "rgba(220,53,69,0.7)" },
        borderColor: rows.map { |r| r[:pnl] >= 0 ? "#28a745" : "#dc3545" },
        borderWidth: 1,
        maxBarThickness: 28
      } ]
    }
  end

  def build_order_status_chart
    groups = @today_orders.group_by do |o|
      if o.completed?                                                  then "Completed"
      elsif %w[pending placed open trigger_pending].include?(o.status) then "Active"
      else "Failed"
      end
    end.transform_values(&:count)
    color_map = { "Completed" => "#28a745", "Active" => "#0d6efd", "Failed" => "#dc3545" }
    {
      labels: groups.keys,
      datasets: [ {
        data: groups.values,
        backgroundColor: groups.keys.map { |k| color_map[k] }
      } ]
    }
  end

  def build_orders_funnel_chart
    rows = @active_strategies.map do |s|
      entries = mode_entries_for(s)
      closed  = entries.count { |o| o.child_orders.any?(&:completed?) }
      open    = entries.count do |o|
        filled = o.completed? || (o.cancelled? && o.filled_quantity.to_i > 0)
        filled && !o.child_orders.any?(&:completed?)
      end
      pending = entries.count { |o| %w[pending placed open trigger_pending].include?(o.status) }
      { name: s.name.truncate(20), closed:, open:, pending:, total: entries.size }
    end
    rows = rows.sort_by { |r| -r[:total] }.first(CHART_STRATEGY_LIMIT)
    {
      labels: rows.map { |r| r[:name] },
      datasets: [
        { label: "Closed",        data: rows.map { |r| r[:closed] },  backgroundColor: "#28a745", maxBarThickness: 28 },
        { label: "Open",          data: rows.map { |r| r[:open] },    backgroundColor: "#0d6efd", maxBarThickness: 28 },
        { label: "Pending Entry", data: rows.map { |r| r[:pending] }, backgroundColor: "#6c757d", maxBarThickness: 28 }
      ]
    }
  end

  def build_intraday_pnl_chart
    closed_pairs = @today_orders.select { |o| o.child_orders.any?(&:completed?) }
    hourly = Hash.new(0)
    closed_pairs.each do |o|
      exit_time = o.child_orders.find(&:completed?)&.created_at
      next unless exit_time
      hour = exit_time.in_time_zone("Asia/Kolkata").strftime("%H:00")
      hourly[hour] += (o.net_pnl || o.realized_pnl || 0)
    end
    sorted = hourly.keys.sort
    cumulative = 0
    points = sorted.map { |h| cumulative += hourly[h]; { time: h, pnl: cumulative.round(2) } }
    color = cumulative >= 0 ? "#28a745" : "#dc3545"
    bg    = cumulative >= 0 ? "rgba(40,167,69,0.1)" : "rgba(220,53,69,0.1)"
    {
      labels: points.map { |p| p[:time] },
      datasets: [ {
        label: "Cumulative P&L (₹)",
        data: points.map { |p| p[:pnl] },
        borderColor: color,
        backgroundColor: bg,
        fill: true,
        tension: 0.4,
        pointRadius: 4
      } ]
    }
  end
end
