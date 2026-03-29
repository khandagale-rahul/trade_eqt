class TradingDaysController < ApplicationController
  def calendar
    @year = params[:year]&.to_i || Date.current.year
    @month = params[:month]&.to_i || Date.current.month

    @start_date = Date.new(@year, @month, 1)
    @end_date = @start_date.end_of_month

    @exceptions = TradingDay.where(date: @start_date..@end_date)
                            .index_by(&:date)
  end
end
