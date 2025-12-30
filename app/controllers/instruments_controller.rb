class InstrumentsController < ApplicationController
  def index
    @instruments = Instrument.includes(:instruments_exchanges).order(name: :asc)
  end
end
