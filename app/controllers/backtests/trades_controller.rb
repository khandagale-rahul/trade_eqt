class Backtests::TradesController < ApplicationController
  before_action :set_backtest

  def index
    @pagy, @trades = pagy(
      @backtest.trades.order(:entry_timestamp),
      limit: 50
    )
  end

  private

  def set_backtest
    @backtest = Current.user.backtests.find(params[:backtest_id])
  end
end
