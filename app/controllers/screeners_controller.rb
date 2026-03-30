class ScreenersController < ApplicationController
  require_non_admin
  before_action :set_screener, only: %i[ edit update destroy ]

  def index
    @screeners = current_user.screeners.includes(:rule_execution)
  end

  def new
    @screener = Screener.new
  end

  def edit
    if @screener.instruments.present?
      @candle_data = TradingEngine::CandleLoader.call(
        instrument_ids: @screener.instruments.map(&:id),
        dependencies: { [ "close", "day" ] => 0 }
      )
    end
  end

  def create
    @screener = current_user.screeners.new(screener_params)

    unless current_user.can_create_screener?
      plan = current_user.current_plan
      flash.now[:alert] = "Screener limit reached. Your plan allows #{plan.max_screeners} #{"screener".pluralize(plan.max_screeners)}."
      return render :new, status: :unprocessable_content
    end

    if @screener.save
      redirect_to edit_screener_path(@screener), notice: "Screener was successfully created."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @screener.update(screener_params)
      if params[:commit] == "Scan"
        if current_user.can_scan_screener?
          evaluate_rule
          current_user.increment_screener_scan_count!
          redirect_to edit_screener_path(@screener), notice: "Screener was successfully updated and Scanned.", status: :see_other
        else
          plan = current_user.current_plan
          redirect_to edit_screener_path(@screener), alert: "Scan limit reached. Your plan allows #{plan.max_screener_scans} scans per #{plan.max_screener_scan_interval} minutes.", status: :see_other
        end
      else
        redirect_to screeners_path, notice: "Screener was successfully updated.", status: :see_other
      end
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @screener.destroy!
    redirect_to screeners_path, notice: "Screener was successfully Deleted.", status: :see_other
  end

  private
    def set_screener
      @screener = current_user.screeners.find_by!(public_uid: params.expect(:id))
    end

    def screener_params
      params.expect(screener: [
        :name,
        :description,
        :raw_rules
      ])
    end

    def evaluate_rule
      @screener.rule_execution&.destroy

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
