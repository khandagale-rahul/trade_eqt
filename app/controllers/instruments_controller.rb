class InstrumentsController < ApplicationController
  def index
    @instruments = Instrument.available_for_trading.includes(:instruments_exchanges).order(name: :asc)
  end
end
