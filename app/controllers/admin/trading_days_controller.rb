module Admin
  class TradingDaysController < ApplicationController
    require_admin
    before_action :set_trading_day, only: %i[edit update destroy toggle_exception]

    def index
      @year = params[:year]&.to_i || Date.current.year
      @trading_days = TradingDay.where(
        date: Date.new(@year, 1, 1)..Date.new(@year, 12, 31)
      ).order(:date)
    end

    def calendar
      @year = params[:year]&.to_i || Date.current.year
      @month = params[:month]&.to_i || Date.current.month

      @start_date = Date.new(@year, @month, 1)
      @end_date = @start_date.end_of_month

      # Get all exceptions for this month
      @exceptions = TradingDay.where(date: @start_date..@end_date)
                              .index_by(&:date)
    end

    def new
      @trading_day = TradingDay.new(date: Date.current)
    end

    def create
      @trading_day = TradingDay.new(trading_day_params)

      if @trading_day.save
        redirect_to admin_trading_days_path, notice: "Trading day exception created successfully."
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit
    end

    def update
      if @trading_day.update(trading_day_params)
        redirect_to admin_trading_days_path, notice: "Trading day updated successfully."
      else
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      year = @trading_day.date.year
      @trading_day.destroy!
      redirect_to admin_trading_days_path(year: year), notice: "Trading day exception removed.", status: :see_other
    end

    def toggle
      date = Date.parse(params[:date])
      trading_day = TradingDay.find_or_initialize_by(date: date)

      if trading_day.new_record?
        # For new records, set opposite of default behavior
        is_weekday = date.wday.between?(1, 5)

        if is_weekday
          # Weekday default is active (trading day)
          # Toggle makes it inactive (holiday)
          trading_day.active = false
          trading_day.category = :holiday
        else
          # Weekend default is inactive (market closed)
          # Toggle makes it active (special trading session)
          trading_day.active = true
          trading_day.category = :special_session
        end
      else
        # For existing records, just toggle active state
        trading_day.active = !trading_day.active
      end

      if trading_day.save
        render json: {
          success: true,
          active: trading_day.active,
          is_exception: true,
          description: trading_day.description,
          category: trading_day.category
        }
      else
        render json: { success: false, errors: trading_day.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def toggle_exception
      @trading_day.active = !@trading_day.active

      if @trading_day.save
        redirect_to admin_trading_days_path(year: @trading_day.date.year), notice: "Exception toggled successfully."
      else
        redirect_to admin_trading_days_path(year: @trading_day.date.year), alert: "Failed to toggle exception."
      end
    end

    private

    def set_trading_day
      @trading_day = TradingDay.find(params[:id])
    end

    def trading_day_params
      params.require(:trading_day).permit(:date, :active, :description, :category)
    end
  end
end
