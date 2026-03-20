module ApplicationHelper
  include Pagy::Frontend

  def current_user
    Current.session&.user
  end

  def nav_link(link, options = {}, &block)
    options[:class] += " active" if current_page?(link)

    link_to link, **options do
      capture(&block)
    end
  end

  def current_theme
    cookies[:theme].presence || "light"
  end

  def human_duration(seconds, precision: 2)
    return "0 ms" if seconds.nil? || seconds.zero?

    if seconds.abs >= 1
      format("%.#{precision}f s", seconds)
    else
      format("%.0f ms", seconds * 1000)
    end
  end
end
