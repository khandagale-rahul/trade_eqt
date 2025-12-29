module ApplicationHelper
  def nav_link(link, options = {}, &block)
    options[:class] += " active" if current_page?(link)

    link_to link, **options do
      capture(&block)
    end
  end
end
