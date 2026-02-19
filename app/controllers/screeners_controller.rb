class ScreenersController < ApplicationController
  require_non_admin
  before_action :set_screener, only: %i[ show edit update destroy scan ]

  def index
    @screeners = current_user.screeners
  end

  def show
  end

  def new
    @screener = Screener.new
  end

  def edit
  end

  def create
    @screener = current_user.screeners.new(screener_params)

    if @screener.save
      evaluate_rule
      redirect_to @screener, notice: "Screener was successfully created."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @screener.update(screener_params)
      @screener.status != "active" ? @screener.rule_execution&.destroy : evaluate_rule
      redirect_to @screener, notice: "Screener was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @screener.destroy!
    redirect_to screeners_path, notice: "Screener was successfully Deleted.", status: :see_other
  end

  def scan
    evaluate_rule
    redirect_to @screener, notice: "Scanned Successfully"
  end

  private
    def set_screener
      @screener = current_user.screeners.find(params.expect(:id))
    end

    def screener_params
      params.expect(screener: [
        :name,
        :status,
        :raw_rules
      ])
    end

    def evaluate_rule
      start_time = Time.zone.now

      instrument_ids = TradingEngine::Rules::Evaluation.new(
        instrument_ids: Instrument.available_for_trading.ids,
        rules: @screener.raw_rules
      ).call

      rule_execution = @screener.create_rule_execution(
        executed_raw_rule: @screener.raw_rules,
        execution_time_in_seconds: (Time.zone.now - start_time)
      )

      if instrument_ids.any?
        rows = instrument_ids.map do |instrument_id|
          {
            rule_execution_id: rule_execution.id,
            instrument_id: instrument_id,
            created_at: Time.current,
            updated_at: Time.current
          }
        end
        RuleExecutions::Instrument.insert_all(rows)
      end
    end
end
