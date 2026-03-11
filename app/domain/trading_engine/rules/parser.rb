require "ripper"

module TradingEngine
  module Rules
    class Parser
      RUBY_KEYWORDS = %w[
        if else elsif end then do begin rescue ensure raise return
        next break yield self true false nil class module def and or not
        in when case for while until
      ].freeze

      def self.parse(expression)
        sexp = Ripper.sexp(expression)
        raise "Invalid rule syntax" if sexp.nil?
        new(sexp).parse
      end

      def initialize(sexp)
        @sexp = sexp
        @max_candles_to_load = {}
        @variables = {}
        @assigned_names = Set.new
      end

      def parse
        statements = @sexp[1].reject { |s| s[0] == :void_stmt }

        raise "Rule must contain at least one expression" if statements.empty?
        raise "Rule must end with a boolean expression, not an assignment" if statements.last[0] == :assign

        non_assign = statements.reject { |s| s[0] == :assign }
        if non_assign.length > 1
          raise "Rule must contain a single expression, got #{non_assign.length}"
        end

        result = nil
        statements.each do |node|
          if node[0] == :assign
            process_assignment(node)
          else
            result = parse_node(node)
          end
        end

        result
      end

      private

      def parse_node(node)
        return nil if node.nil?

        case node[0]
        when :binary
          parse_binary(node)
        when :method_add_arg
          parse_function(node)
        when :args_add_block
          parse_args_add_block(node)
        when :@int
          node[1].to_i
        when :@float
          node[1].to_f
        when :string_literal
          parse_string(node)
        when :paren
          parse_node(node[1][0])
        when :if, :elsif
          parse_if(node)
        when :else
          parse_else(node)
        when :void_stmt
          nil
        when :var_ref, :vcall
          parse_var_ref(node)
        when :assign
          raise "Variable assignments are not allowed inside expressions"
        else
          raise "Unsupported AST node: #{node[0]}"
        end
      end

      def parse_binary(node)
        _, left, operator, right = node

        {
          op: operator.to_s,
          left: parse_node(left),
          right: parse_node(right)
        }
      end

      def parse_function(node)
        _, fcall, arg_paren = node

        fn_name = fcall[1][1]
        args = extract_args(arg_paren)
        set_max_candles_to_load(fn_name, args)

        {
          fn: fn_name,
          parameters: args
        }
      end

      def extract_args(arg_paren)
        return [] unless arg_paren

        parse_node(arg_paren[1]) || []
      end

      def parse_args_add_block(node)
        _, args, _block = node
        args.map { |arg| parse_node(arg) }
      end

      def parse_string(node)
        node[1][1][1]
      end

      def parse_if(node)
        _, condition, body_stmts, else_clause = node

        {
          type: :if,
          condition: parse_node(condition),
          true_branch: extract_if_body(body_stmts),
          false_branch: else_clause ? parse_node(else_clause) : nil
        }
      end

      def parse_else(node)
        _, stmts = node
        extract_if_body(stmts)
      end

      def extract_if_body(stmts)
        valid = stmts.reject { |s| s[0] == :void_stmt }
        raise "if/else body must contain an expression" if valid.empty?
        raise "if/else body must end with a boolean expression, not an assignment" if valid.last[0] == :assign

        non_assign = valid.reject { |s| s[0] == :assign }
        if non_assign.length > 1
          raise "if/else body must contain a single expression, got #{non_assign.length}"
        end

        saved_variables      = @variables.dup
        saved_assigned_names = @assigned_names.dup

        valid.each { |node| process_assignment(node) if node[0] == :assign }
        result = parse_node(valid.last)

        @variables      = saved_variables
        @assigned_names = saved_assigned_names

        result
      end

      def set_max_candles_to_load(fn_name, args)
        return unless TradingEngine::TechnicalIndicators::Registry.names.include?(fn_name)

        num = args[1] || 1
        @max_candles_to_load[args[0]] = [ num, @max_candles_to_load[args[0]] || 0 ].max
      end

      def process_assignment(node)
        _, var_field, rhs = node
        name = var_field[1][1]

        if @assigned_names.include?(name)
          raise "Variable '#{name}' is already assigned and cannot be reassigned"
        end

        if RUBY_KEYWORDS.include?(name)
          raise "Variable name '#{name}' is a reserved Ruby keyword"
        end

        if TradingEngine::TechnicalIndicators::Registry.names.include?(name)
          raise "Variable name '#{name}' conflicts with a built-in indicator name"
        end

        @assigned_names.add(name)
        @variables[name] = parse_node(rhs)
      end

      def parse_var_ref(node)
        # :var_ref => [:var_ref, [:@ident, "name", ...]]
        # :vcall   => [:vcall, [:@ident, "name", ...]]
        ident = node[1]
        name = ident[1]

        raise "Undefined variable: '#{name}'" unless @variables.key?(name)

        deep_clone(@variables[name])
      end

      def deep_clone(obj)
        case obj
        when Hash
          obj.transform_values { |v| deep_clone(v) }
        when Array
          obj.map { |v| deep_clone(v) }
        else
          obj
        end
      end
    end
  end
end
