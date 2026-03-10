require "ripper"

module TradingEngine
  module Rules
    class Parser
      def self.parse(expression)
        sexp = Ripper.sexp(expression)
        new(sexp).parse
      end

      def initialize(sexp)
        @sexp = sexp
        @max_candles_to_load = {}
      end

      def parse
        node = @sexp[1][0]
        parse_node(node)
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
        if valid.empty?
          raise "if/else body must contain an expression"
        elsif valid.length > 1
          raise "if/else body must contain a single expression, got #{valid.length}"
        end
        parse_node(valid.first)
      end

      def set_max_candles_to_load(fn_name, args)
        return unless TradingEngine::TechnicalIndicators::Registry.names.include?(fn_name)

        num = args[1] || 1
        @max_candles_to_load[args[0]] = [ num, @max_candles_to_load[args[0]] || 0 ].max
      end
    end
  end
end
