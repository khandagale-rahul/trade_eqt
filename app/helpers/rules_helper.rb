module RulesHelper
  def format_rule(raw_rule)
    return "" if raw_rule.blank?
    raw_rule.gsub(/ (&&|\|\|) /, " \\1\n").strip
  end

  def humanize_rule(raw_rule)
    return [] if raw_rule.blank?
    ast = TradingEngine::Rules::Parser.parse(raw_rule)
    TradingEngine::Rules::Humanizer.call(ast)
  rescue
    []
  end
end
