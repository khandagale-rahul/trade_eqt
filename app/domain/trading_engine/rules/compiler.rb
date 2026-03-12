module TradingEngine
  module Rules
    class Compiler
      def self.call(ast)
        new(ast).compile
      end

      def initialize(ast)
        @ast = ast
        @dependencies = {}
      end

      def compile
        node = compile_node(@ast)
        node[:dependencies] = @dependencies
        node
      end

      private

      attr_reader :dependencies

      def compile_node(node)
        if node.is_a?(Integer) || node.is_a?(Float)
          node
        elsif node[:type] == :if
          {
            type: :conditional,
            condition: compile_node(node[:condition]),
            true_branch: compile_node(node[:true_branch]),
            false_branch: node[:false_branch] ? compile_node(node[:false_branch]) : nil
          }
        elsif node[:op]
          {
            type: :binary,
            op: node[:op],
            left: compile_node(node[:left]),
            right: compile_node(node[:right])
          }
        else
          register_dependency(node)
          {
            type: :indicator,
            name: node[:fn],
            parameters: node[:parameters],
            key: [ node[:fn], node[:parameters] ].flatten
          }
        end
      end

      def register_dependency(node)
        if node[:parameters].empty?
          set_default_dependency
        elsif moving_average_indicator?(node[:fn])
          set_moving_average_dependency(node)
        else
          set_ohlc_dependency(node)
        end
      end

      def set_default_dependency
        key = [ "close", "day" ]
        dependencies[key] ||= 1
      end

      # open, high, low, close dependencies
      def set_ohlc_dependency(node)
        return unless [ "open", "high", "low", "close" ].include?(node[:fn])

        key = [ node[:fn], node[:parameters][0] ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], node[:parameters][1], 1 ].max
      end

      def moving_average_indicator?(fn)
        %w[sma ema].include?(fn)
      end

      def set_moving_average_dependency(node)
        interval = node[:parameters][0]
        period = node[:parameters][1]
        # EMA needs 2x period for warm-up, SMA needs exactly period candles
        candles_needed = node[:fn] == "ema" ? period * 2 : period
        max_offset = candles_needed - 1

        key = [ node[:fn], interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], max_offset ].max
      end
    end
  end
end
