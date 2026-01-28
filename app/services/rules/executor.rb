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

    def self.call(plan:, instrument_id:, data:)
      new(plan, instrument_id, data).execute
    end

    def initialize(plan, instrument_id, data)
      @plan = plan
      @instrument_id = instrument_id
      @data = data
      @context = { indicator_cache: {} }
    end

    def execute
      eval_node(@plan)
    end

    private

    def eval_node(node)
      return node if node.is_a?(Integer) || node.is_a?(Float)

      case node[:type]
      when :binary
        op = node[:op]

        if op == "&&"
          left = eval_node(node[:left])
          return false unless left
          return eval_node(node[:right])
        end

        if op == "||"
          left = eval_node(node[:left])
          return true if left
          return eval_node(node[:right])
        end

        left = eval_node(node[:left])
        right = eval_node(node[:right])

        operator_fn = OPERATOR_MAP[op]
        raise SecurityError, "Invalid operator: #{op}" unless operator_fn

        operator_fn.call(left, right)

      when :indicator
        indicator_class = TechnicalIndicators::Registry.class_for(node[:name])
        raise SecurityError, "Unknown indicator: #{node[:name]}" unless indicator_class

        indicator_class
          .new(instrument_id: @instrument_id, data: @data, context: @context)
          .value(*node[:parameters])
      end
    end
  end
end
