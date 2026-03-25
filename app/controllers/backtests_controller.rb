class BacktestsController < ApplicationController
  require_non_admin
  before_action :set_backtests
  before_action :set_backtest, only: %i[ show destroy ]

  ASYNC_THRESHOLD = 500

  def index
  end

  def new
    @backtest = @backtests.new(position_type: :long)
    set_prerequisites
  end

  def create
    @backtest = @backtests.new(backtest_params)

    instrument_ids = params.dig(:backtest, :instrument_ids)&.reject(&:blank?) || []
    if instrument_ids.empty?
      @backtest.errors.add(:base, "At least one instrument must be selected")
      set_prerequisites
      render :new, status: :unprocessable_content
      return
    end

    ActiveRecord::Base.transaction do
      if @backtest.save
        attach_instruments(instrument_ids)
        run_or_enqueue
      else
        set_prerequisites
        render :new, status: :unprocessable_content
        raise ActiveRecord::Rollback
      end
    end

    redirect_to @backtest, notice: "Backtest was successfully created." if @backtest.persisted? && !performed?
  end

  def show
    @trades = @backtest.trades.includes(:instrument).order(:entry_timestamp)
  end

  def destroy
    @backtest.destroy!
    redirect_to backtests_path, notice: "Backtest was successfully deleted.", status: :see_other
  end

  def validate_rule
    rule_text = params[:rule].to_s.strip
    return render json: { valid: true } if rule_text.blank?

    ast = TradingEngine::Rules::Parser.parse(rule_text)
    TradingEngine::Rules::Validator.call(ast)
    render json: { valid: true }
  rescue TradingEngine::Rules::ValidationError => e
    render json: { valid: false, error: e.message }, status: :unprocessable_entity
  rescue => e
    render json: { valid: false, error: "Syntax error in rule" }, status: :unprocessable_entity
  end

  private

  def set_backtests
    @backtests = current_user.backtests
  end

  def set_backtest
    @backtest = @backtests.find(params.expect(:id))
  end

  def set_prerequisites
    @market_indices = MarketIndex.order(:title)
    instruments = Instrument.available_for_trading.order(:name).includes(:market_indices_instruments)
    @instruments_json = instruments.map { |i|
      { id: i.id, name: i.name, index_ids: i.market_indices_instruments.map(&:market_index_id) }
    }.to_json
    @selected_instrument_ids = @backtest.instrument_ids
  end

  def attach_instruments(instrument_ids)
    rows = instrument_ids.map { |id| { backtest_id: @backtest.id, instrument_id: id.to_i } }
    Backtests::Instrument.insert_all(rows)
  end

  def run_or_enqueue
    trading_days = (@backtest.end_date - @backtest.start_date).to_i
    workload = @backtest.instruments.count * trading_days

    if workload > ASYNC_THRESHOLD
      Backtests::RunJob.perform_async(@backtest.id)
    else
      TradingEngine::Backtesting::Runner.call(backtest: @backtest)
    end
  end

  def backtest_params
    params.require(:backtest).permit(
      :name,
      :entry_rule,
      :exit_rule,
      :position_type,
      :stop_loss_enabled,
      :stop_loss_percentage,
      :start_date,
      :end_date
    )
  end
end
