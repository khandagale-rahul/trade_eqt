class BacktestsController < ApplicationController
  require_non_admin
  before_action :set_backtests
  before_action :set_backtest, only: %i[ show edit update destroy rerun ]

  ASYNC_THRESHOLD = 500

  def index
  end

  def new
    @backtest = @backtests.new(position_type: :long)
    set_prerequisites
  end

  def edit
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

    # Validate all instrument IDs exist before entering the transaction so a bad
    # ID causes a user-visible form error rather than an FK constraint exception.
    valid_ids = Instrument.where(id: instrument_ids.map(&:to_i)).pluck(:id)
    if valid_ids.size != instrument_ids.size
      @backtest.errors.add(:base, "One or more selected instruments are invalid")
      set_prerequisites
      render :new, status: :unprocessable_content
      return
    end

    # run_or_enqueue is intentionally kept outside the transaction: if the sync
    # runner raises, we want the backtest record (and its :failed status) to
    # persist — a rolled-back transaction would destroy both.
    saved = ActiveRecord::Base.transaction do
      if @backtest.save
        attach_instruments(valid_ids)
        true
      else
        set_prerequisites
        render :new, status: :unprocessable_content
        raise ActiveRecord::Rollback
      end
    end

    if saved
      begin
        run_or_enqueue
      rescue StandardError
        # Runner already persists status: :failed with error_message before
        # re-raising. Redirect to the show page so the failure is visible.
      end
      redirect_to @backtest, notice: "Backtest was successfully created."
    end
  end

  def update
    instrument_ids = params.dig(:backtest, :instrument_ids)&.reject(&:blank?) || []
    if instrument_ids.empty?
      @backtest.errors.add(:base, "At least one instrument must be selected")
      set_prerequisites
      render :edit, status: :unprocessable_content
      return
    end

    valid_ids = Instrument.where(id: instrument_ids.map(&:to_i)).pluck(:id)
    if valid_ids.size != instrument_ids.size
      @backtest.errors.add(:base, "One or more selected instruments are invalid")
      set_prerequisites
      render :edit, status: :unprocessable_content
      return
    end

    saved = ActiveRecord::Base.transaction do
      if @backtest.update(backtest_params)
        @backtest.backtests_instruments.delete_all
        attach_instruments(valid_ids)
        true
      else
        set_prerequisites
        render :edit, status: :unprocessable_content
        raise ActiveRecord::Rollback
      end
    end

    redirect_to @backtest, notice: "Backtest was successfully updated." if saved
  end

  def show
    @trades = @backtest.trades.includes(:instrument).order(:entry_timestamp)
  end

  def rerun
    @backtest.trades.delete_all
    @backtest.update!(status: :pending, summary_stats: nil, error_message: nil)
    begin
      run_or_enqueue
    rescue StandardError
      # Runner persists :failed status — redirect to show so failure is visible
    end
    redirect_to @backtest, notice: "Backtest re-run started."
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

  def attach_instruments(valid_ids)
    rows = valid_ids.map { |id| { backtest_id: @backtest.id, instrument_id: id } }
    Backtests::Instrument.insert_all(rows)
  end

  def run_or_enqueue
    # Use a 5/7 approximation to convert calendar days to trading days, giving a
    # more accurate workload estimate for the async threshold check.
    calendar_days = (@backtest.end_date - @backtest.start_date).to_i
    trading_days = (calendar_days * 5.0 / 7).ceil
    workload = @backtest.instruments.count * trading_days

      # if workload > ASYNC_THRESHOLD
      #   Backtests::RunJob.perform_async(@backtest.id)
      # else
      TradingEngine::Backtesting::Runner.call(backtest: @backtest)
    # end
  end

  def backtest_params
    params.require(:backtest).permit(
      :name,
      :entry_rule,
      :exit_rule,
      :position_type,
      :quantity_mode,
      :quantity,
      :max_margin_per_order,
      :daily_max_entries,
      :stop_loss_enabled,
      :stop_loss_percentage,
      :trailing_sl_enabled,
      :trail_percentage,
      :trail_step_percentage,
      :start_date,
      :end_date
    )
  end
end
