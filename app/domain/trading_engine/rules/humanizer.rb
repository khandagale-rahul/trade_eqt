module TradingEngine
  module Rules
    class Humanizer
      COMPARISON_OPS = {
        ">"  => "is greater than",
        "<"  => "is less than",
        ">=" => "is at least",
        "<=" => "is at most",
        "==" => "equals",
        "!=" => "is not equal to"
      }.freeze

      ARITHMETIC_OPS = {
        "*" => "×",
        "/" => "÷",
        "+" => "+",
        "-" => "−"
      }.freeze

      INTERVALS = {
        "day"   => "Day",
        "5minute"  => "5-minute",
        "15minute" => "15-minute",
        "30minute" => "30-minute",
        "hour"  => "Hourly"
      }.freeze

      # Returns a recursive structure:
      #   Node = String | { all: Array<Node> } | { any: Array<Node> }
      #
      # Top-level is always an Array<Node> (implicit "all").
      def self.call(ast)
        new.collect_and_branches(ast)
      end

      def collect_and_branches(node)
        return [ humanize_expr(node) ] unless node.is_a?(Hash)

        case node[:op]
        when "&&"
          collect_and_branches(node[:left]) + collect_and_branches(node[:right])
        when "||"
          [ { any: collect_or_branches(node) } ]
        else
          [ humanize_node(node) ]
        end
      end

      def collect_or_branches(node)
        return [ humanize_expr(node) ] unless node.is_a?(Hash)

        case node[:op]
        when "||"
          collect_or_branches(node[:left]) + collect_or_branches(node[:right])
        when "&&"
          [ { all: collect_and_branches(node) } ]
        else
          [ humanize_node(node) ]
        end
      end

      private

      def humanize_expr(node)
        return node.to_s unless node.is_a?(Hash)

        if node[:fn]
          humanize_indicator(node)
        elsif COMPARISON_OPS[node[:op]]
          "#{humanize_expr(node[:left])} #{COMPARISON_OPS[node[:op]]} #{humanize_expr(node[:right])}"
        elsif ARITHMETIC_OPS[node[:op]]
          "#{humanize_expr(node[:left])} #{ARITHMETIC_OPS[node[:op]]} #{humanize_expr(node[:right])}"
        else
          node.inspect
        end
      end

      def humanize_node(node)
        node[:type] == :if ? humanize_conditional(node) : humanize_expr(node)
      end

      def humanize_conditional(node)
        result = { if: humanize_expr(node[:condition]), then: humanize_expr(node[:true_branch]) }
        result[:else] = humanize_node(node[:false_branch]) if node[:false_branch]
        result
      end

      def humanize_indicator(node)
        case node[:fn]
        when "ltp"          then "LTP"
        when "current_time" then "Current Time"
        when "parse_time"
          h, m = node[:parameters]
          format("%d:%02d", h, m)
        when "close", "open", "high", "low"
          interval, offset = node[:parameters]
          "#{offset_label(offset, interval)} #{INTERVALS[interval]} #{node[:fn].capitalize}"
        else
          node[:fn]
        end
      end

      def offset_label(offset, interval)
        return "Today's" if offset == 0 && interval == "day"
        return "Current" if offset == 0
        return "Previous" if offset == 1
        "#{offset} #{interval}s ago"
      end
    end
  end
end
