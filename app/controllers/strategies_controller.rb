class StrategiesController < ApplicationController
  require_non_admin
  before_action :set_strategies
  before_action :set_strategy, only: %i[ show edit update destroy deploy deactivate todays_execution instruments ]
  before_action :set_rule_executions, only: %i[ show todays_execution ]

  def index
    @strategies = @strategies.where(status: params[:status]) if params[:status].present?
    @strategies = @strategies.includes(pre_rule_execution: :rule_executions_instruments)
    @strategy_pnl_stats = compute_strategy_pnl_stats
  end

  def show
    load_pre_rule_instrument_data if @strategy.is_custom? && @strategy.pre_rule_execution&.instruments&.any?
  end

  def todays_execution
    render layout: false
  end

  def instruments
    load_pre_rule_instrument_data if @strategy.is_custom? && @strategy.pre_rule_execution&.instruments&.any?
    render layout: false
  end

  def new
    @strategy = @strategies.new(pre_scan_type: "custom")
    set_prerequisites
  end

  def edit
    set_prerequisites
  end

  def create
    @strategy = @strategies.new(strategy_params)

    unless current_user.can_create_strategy?
      plan = current_user.current_plan
      set_prerequisites
      flash.now[:alert] = "Strategy limit reached. Your plan allows #{plan.max_strategies} #{"strategy".pluralize(plan.max_strategies)}."
      return render :new, status: :unprocessable_content
    end

    if @strategy.save
      redirect_to @strategy, notice: "Strategy was successfully created."
    else
      set_prerequisites
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @strategy.update(strategy_params)
      redirect_to edit_strategy_path(@strategy), notice: "Strategy was successfully updated.", status: :see_other
    else
      set_prerequisites
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @strategy.destroy!
    redirect_to strategies_path, notice: "Strategy was successfully destroyed.", status: :see_other
  end

  def deploy
    mode = params[:mode]
    unless %w[live simulation].include?(mode)
      return redirect_to strategies_path, alert: "Invalid deployment mode."
    end

    event = mode == "live" ? :go_live : :go_simulation

    plan_check = mode == "live" ? :can_create_live_strategy? : :can_create_simulation_strategy?

    unless current_user.send(plan_check)
      plan = current_user.current_plan
      limit = mode == "live" ? plan.max_live_strategies : plan.max_simulation_strategies
      flash[:alert] = "#{mode.capitalize} strategy limit reached. Your plan allows #{limit} #{mode} #{"strategy".pluralize(limit)}."
      return redirect_to strategies_path
    end

    if @strategy.send("may_#{event}?")
      @strategy.send("#{event}!")
      flash[:notice] = "Strategy activated in #{mode} mode."
    else
      flash[:alert] = @strategy.errors.any? ? @strategy.errors.full_messages.join(", ") : "Strategy cannot be activated from its current state."
    end
    redirect_to strategies_path
  end

  def deactivate
    if @strategy.may_deactivate?
      @strategy.deactivate!
      flash[:notice] = "Strategy deactivated successfully."
    else
      flash[:alert] = "Strategy cannot be deactivated from its current state."
    end
    redirect_to strategies_path
  end

  def validate_rule
    rule_text = params[:rule].to_s.strip
    return render json: { valid: true } if rule_text.blank?

    rule_type = params[:rule_type]&.to_sym
    ast = TradingEngine::Rules::Parser.parse(rule_text)
    TradingEngine::Rules::Validator.call(ast, rule_type: rule_type)
    render json: { valid: true }
  rescue TradingEngine::Rules::ValidationError => e
    render json: { valid: false, error: e.message }, status: :unprocessable_entity
  rescue => e
    render json: { valid: false, error: "Syntax error in rule" }, status: :unprocessable_entity
  end

  private
    def set_strategies
      @strategies = current_user.strategies
    end

    def set_strategy
      @strategy = @strategies.find_by!(public_uid: params.expect(:id))
    end

    def set_prerequisites
      @screeners = current_user.screeners.order(:name)
      @pre_rule_execution = @strategy.pre_rule_execution || @strategy.build_pre_rule_execution
      @market_indices = MarketIndex.order(:title)
      instruments = Instrument.available_for_trading.order(:name).includes(:market_indices_instruments)
      @instruments_json = instruments.map { |i|
        { id: i.id, name: i.name, index_ids: i.market_indices_instruments.map(&:market_index_id) }
      }.to_json
      @selected_instrument_ids = @pre_rule_execution.instrument_ids
    end

    def set_rule_executions
      @todays_execution = @strategy.todays_execution
      return unless @todays_execution

      @entry_rule_executions = @todays_execution.entry_rule_executions.order(id: :desc).includes(:instruments)
      @exit_rule_executions = @todays_execution.exit_rule_executions.order(id: :desc).includes(:instruments)
    end

    def load_pre_rule_instrument_data
      instruments = @strategy.pre_rule_execution.instruments
      instrument_ids = instruments.map(&:id)

      @pre_rule_candle_data = TradingEngine::CandleLoader.call(
        instrument_ids: instrument_ids,
        dependencies: { [ "close", "day" ] => 1 }
      )

      @pre_rule_ltp_mapping = {}
      instruments.each do |instrument|
        @pre_rule_ltp_mapping[instrument.id] = TradingEngine::TechnicalIndicators::Ltp
          .new(instrument_id: instrument.id, data: @pre_rule_candle_data[instrument.id], context: { indicator_cache: {} })
          .value
      end
    end

    def compute_strategy_pnl_stats
      strategy_ids = @strategies.map(&:id)
      return {} if strategy_ids.empty?

      all_orders = Order
        .where(strategy_id: strategy_ids, parent_order_id: nil)
        .includes(:charge, :parent_order, child_orders: [ :charge ])
        .to_a
        .group_by(&:strategy_id)

      @strategies.each_with_object({}) do |strategy, stats|
        orders = all_orders[strategy.id] || []

        orders = case strategy.status
        when "live"       then orders.select { |o| o.broker_order_id.present? }
        when "simulation" then orders.select { |o| o.broker_order_id.nil? }
        else orders
        end

        closed = orders.select { |o| o.child_orders.any?(&:completed?) }

        gross   = closed.sum { |o| o.realized_pnl || 0 }
        net     = closed.sum { |o| o.net_pnl || o.realized_pnl || 0 }
        charges = gross - net
        days    = orders.map { |o| o.created_at.in_time_zone("Asia/Kolkata").to_date }.uniq.count

        stats[strategy.id] = { gross:, charges:, net:, total_orders: orders.size, days: }
      end
    end

    def strategy_params
      params.fetch(:strategy, {}).permit(
        :name,
        :entry_rule,
        :exit_rule,
        :description,
        :pre_scan_type,
        :screener_id,
        :run_screener_at,
        :api_configuration_id,
        :entry_order_type,
        :exit_order_type,
        :product_type,
        :quantity_mode,
        :quantity,
        :max_margin_per_order,
        :daily_max_entry,
        :status,
        :position_type,
        :stop_loss_enabled,
        :stop_loss_percentage,
        :trailing_sl_enabled,
        :trail_percentage,
        :trail_step_percentage,
        pre_rule_execution_attributes: [
          :id,
          instrument_ids: []
        ]
      )
    end
end
