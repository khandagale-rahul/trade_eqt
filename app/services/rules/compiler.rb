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
        return
      end

      key = [ node[:fn], node[:parameters][0] ]
      dependencies[key] ||= 0
      dependencies[key] = [ dependencies[key], node[:parameters][1], 1 ].max
    end

    def set_default_dependency
      key = [ "close", "day" ]
      dependencies[key] ||= 1
    end
  end
end
