class ScreenersController < ApplicationController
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
      redirect_to @screener, notice: "Screener was successfully created."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @screener.update(screener_params)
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
    filtered_instrument_ids = []

    ActiveRecord::Base.transaction(requires_new: true) do
      Instrument.find_each(batch_size: 100) do |instrument|
        service = Screeners::RuleEvaluationService.new(instrument: instrument, rules: @screener.raw_rules)
        is_rule_satisfied = service.call

        filtered_instrument_ids << instrument.id if is_rule_satisfied
      end
      raise ActiveRecord::Rollback
    end

    if filtered_instrument_ids.any?
      rule_execution = @screener.create_rule_execution(executed_at: Time.current, executed_raw_rule: @screener.raw_rules)
      rows = filtered_instrument_ids.map do |instrument_id|
        {
          rule_execution_id: rule_execution.id,
          instrument_id: instrument_id,
          created_at: Time.current,
          updated_at: Time.current
        }
      end
      RuleExecutions::Instrument.insert_all(rows)
    end

    redirect_to @screener, notice: "Scanned Successfully"
  end

  private
    def set_screener
      @screener = current_user.screeners.find(params.expect(:id))
    end

    def screener_params
      params.expect(screener: [
        :name,
        :user_id,
        :status,
        :raw_rules
      ])
    end
end
