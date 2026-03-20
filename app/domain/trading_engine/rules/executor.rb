module TradingEngine
  module Rules
    class Executor
      # Safe operator mapping to prevent code injection
      OPERATOR_MAP = {
        "<" => ->(left, right) { left < right },
        ">" => ->(left, right) { left > right },
        "<=" => ->(left, right) { left <= right },
        ">=" => ->(left, right) { left >= right },
        "==" => ->(left, right) { left == right },
        "!=" => ->(left, right) { left != right },
        "&&" => ->(left, right) { left && right },
        "||" => ->(left, right) { left || right },
        "+" => ->(left, right) { left + right },
        "-" => ->(left, right) { left - right },
        "*" => ->(left, right) { left * right },
        "/" => ->(left, right) { left / right },
        "%" => ->(left, right) { left % right }
      }.freeze

      def self.call(plan:, instrument_id:, data:, context: {})
        new(plan, instrument_id, data, context).execute
      end

      def initialize(plan, instrument_id, data, context = {})
        @plan = plan
        @instrument_id = instrument_id
        @data = data
        @context = { indicator_cache: {} }.merge(context)
      end

      def execute
        eval_node(@plan)
      end

      private

      def eval_node(node)
        return node if node.is_a?(Integer) || node.is_a?(Float)

        case node[:type]
        when :conditional
          if eval_node(node[:condition])
            eval_node(node[:true_branch])
          elsif node[:false_branch]
            eval_node(node[:false_branch])
          else
            false
          end
        when :binary
          op = node[:op]
          operator_fn = OPERATOR_MAP[op]
          raise SecurityError, "Invalid operator: #{op}" unless operator_fn

          left = eval_node(node[:left])

          if op == "&&"
            return false unless left
            return eval_node(node[:right])
          end

          if op == "||"
            return true if left
            return eval_node(node[:right])
          end

          right = eval_node(node[:right])

          if left.nil? || right.nil?
            return false
          end

          begin
            operator_fn.call(left, right)
          rescue => e
            notify_exception(e, node[:left], left, node[:right], right)
            false
          end
        when :indicator
          indicator_class = TradingEngine::TechnicalIndicators::Registry.class_for(node[:name])
          raise SecurityError, "Unknown indicator: #{node[:name]}" unless indicator_class

          indicator_class
            .new(instrument_id: @instrument_id, data: @data, context: @context)
            .value(*node[:parameters])
        end
      end

      def notify_exception(exception, left_node, left_val, right_node, right_val)
        error_details = {
          exception: exception,
          left_node: left_node,
          left_val: left_val,
          right_node: right_node,
          right_val: right_val,
          message: exception.message,
          instrument_id: @instrument_id
        }
        Sentry.capture_exception(exception, extra: error_details) if defined?(Sentry)
      end
    end
  end
end
