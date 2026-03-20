class Public::ScreenersController < ApplicationController
  allow_unauthenticated_access
  layout "public"

  def show
    @suggestions = TradingEngine::TechnicalIndicators::Registry.editor_suggestions
  end

  def scan
    @raw_rules = params[:raw_rules].to_s.strip
    @suggestions = TradingEngine::TechnicalIndicators::Registry.editor_suggestions

    if @raw_rules.blank?
      flash.now[:alert] = "Please enter rules to scan."
      return render :show
    end

    begin
      ast = TradingEngine::Rules::Parser.parse(@raw_rules)
      TradingEngine::Rules::Validator.call(ast)
    rescue TradingEngine::Rules::ValidationError => e
      flash.now[:alert] = "Invalid rules: #{e.message}"
      return render :show
    rescue => e
      flash.now[:alert] = "Syntax error in rules."
      return render :show
    end

    start_time = Time.zone.now

    instrument_ids = TradingEngine::Rules::Evaluation.new(
      instrument_ids: Instrument.available_for_trading.ids,
      rules: @raw_rules
    ).call

    @execution_time = Time.zone.now - start_time

    if instrument_ids.any?
      @instruments = Instrument.where(id: instrument_ids)
      @candle_data = TradingEngine::CandleLoader.call(
        instrument_ids: instrument_ids,
        dependencies: { [ "close", "day" ] => 0 }
      )
    else
      @instruments = Instrument.none
      @candle_data = {}
    end

    render :show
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
end
