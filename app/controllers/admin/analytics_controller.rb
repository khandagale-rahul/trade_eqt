module Admin
  class AnalyticsController < ApplicationController
    require_admin

    def index
      @total_visits    = PageVisit.count
      @today_visits    = PageVisit.today.count
      @unique_visitors = PageVisit.distinct.count(:ip_address)
      @today_unique    = PageVisit.today.distinct.count(:ip_address)

      @daily_visits = PageVisit.last_n_days(30)
                               .group("DATE(created_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Kolkata')")
                               .order("1")
                               .count

      @top_pages = PageVisit.group(:path)
                            .order("count_all DESC")
                            .limit(10)
                            .count

      @pagy, @recent_visits = pagy(PageVisit.order(created_at: :desc).includes(:user), limit: 25)
    end
  end
end
