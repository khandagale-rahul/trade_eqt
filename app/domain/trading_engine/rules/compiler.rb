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
        klass = TradingEngine::TechnicalIndicators::Registry.class_for(node[:fn])
        if klass&.respond_to?(:compute_dependency)
          klass.compute_dependency(node[:fn], node[:parameters], dependencies)
        else
          dependencies[[ "close", "day" ]] ||= 1
        end
      end
    end
  end
end
