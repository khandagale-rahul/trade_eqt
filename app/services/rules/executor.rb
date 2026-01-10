module Rules
  class Executor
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
      return node if node.is_a?(Integer)

      case node[:type]
      when :binary
        left = eval_node(node[:left])
        right = eval_node(node[:right])

        if node[:op] == "&&"
          left && right
        elsif node[:op] == "||"
          left || right
        else
          left.public_send(node[:op], right)
        end

      when :indicator
        indicator_class = TechnicalIndicators::Registry.class_for(node[:name])
        indicator_class
          .new(instrument: @instrument, data: @data, context: @context)
          .send(:value, *node[:parameters])
      end
    end
  end
end
