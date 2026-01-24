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

    def self.call(plan:, instrument:, data:)
      new(plan, instrument, data).execute
    end

    def initialize(plan, instrument, data)
      @plan = plan
      @instrument = instrument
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
        left = eval_node(node[:left])
        right = eval_node(node[:right])

        operator_fn = OPERATOR_MAP[node[:op]]
        raise SecurityError, "Invalid operator: #{node[:op]}" unless operator_fn

        operator_fn.call(left, right)

      when :indicator
        indicator_class = TechnicalIndicators::Registry.class_for(node[:name])
        raise SecurityError, "Unknown indicator: #{node[:name]}" unless indicator_class

        indicator_class
          .new(instrument: @instrument, data: @data, context: @context)
          .value(*node[:parameters])
      end
    end
  end
end
