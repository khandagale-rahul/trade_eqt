module ApplicationHelper
  include Pagy::Frontend

  def current_user
    Current.session&.user
  end

  def nav_link(link, options = {}, &block)
    normalized = link.chomp("/")
    is_active = normalized.empty? ? request.path == "/" : request.path.start_with?(normalized)
    options[:class] += " active" if is_active

    link_to link, **options do
      capture(&block)
    end
  end

  def menu_open?(*paths)
    paths.any? { |p| request.path.start_with?(p.chomp("/")) }
  end

  def current_theme
    cookies[:theme].presence || "dark"
  end

  def linkify(text)
    escaped = h(text)
    linked = escaped.gsub(URI::DEFAULT_PARSER.make_regexp(%w[http https])) { |url|
      "<a href=\"#{url}\" target=\"_blank\" rel=\"noopener noreferrer\">#{url}</a>"
    }
    sanitize(linked, tags: %w[a], attributes: %w[href target rel])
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
