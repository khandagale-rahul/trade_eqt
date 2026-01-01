class Instruments::HistoricalCandlesController < ApplicationController
  before_action :set_instruments_historical_candle, only: %i[ show edit update destroy ]

  # GET /instruments/historical_candles or /instruments/historical_candles.json
  def index
    @instruments_historical_candles = Instruments::HistoricalCandle.all
  end

  # GET /instruments/historical_candles/1 or /instruments/historical_candles/1.json
  def show
  end

  # GET /instruments/historical_candles/new
  def new
    @instruments_historical_candle = Instruments::HistoricalCandle.new
  end

  # GET /instruments/historical_candles/1/edit
  def edit
  end

  # POST /instruments/historical_candles or /instruments/historical_candles.json
  def create
    @instruments_historical_candle = Instruments::HistoricalCandle.new(instruments_historical_candle_params)

    respond_to do |format|
      if @instruments_historical_candle.save
        format.html { redirect_to @instruments_historical_candle, notice: "Historical candle was successfully created." }
        format.json { render :show, status: :created, location: @instruments_historical_candle }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @instruments_historical_candle.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /instruments/historical_candles/1 or /instruments/historical_candles/1.json
  def update
    respond_to do |format|
      if @instruments_historical_candle.update(instruments_historical_candle_params)
        format.html { redirect_to @instruments_historical_candle, notice: "Historical candle was successfully updated.", status: :see_other }
        format.json { render :show, status: :ok, location: @instruments_historical_candle }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @instruments_historical_candle.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /instruments/historical_candles/1 or /instruments/historical_candles/1.json
  def destroy
    @instruments_historical_candle.destroy!

    respond_to do |format|
      format.html { redirect_to instruments_historical_candles_path, notice: "Historical candle was successfully destroyed.", status: :see_other }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_instruments_historical_candle
      @instruments_historical_candle = Instruments::HistoricalCandle.find(params.expect(:id))
    end

    # Only allow a list of trusted parameters through.
    def instruments_historical_candle_params
      params.fetch(:instruments_historical_candle, {})
    end
end
