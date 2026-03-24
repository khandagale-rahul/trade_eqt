module TradingEngine
  module Rules
    class Validator
      ALLOWED_OPERATORS = %w[< > <= >= == != && || * / + - %].freeze
      BOOLEAN_OPERATORS = %w[< > <= >= == != && ||].freeze
      ALLOWED_INTERVALS = %w[day 5minute 15minute].freeze

      def self.call(ast, rule_type: nil)
        new(ast, rule_type: rule_type).validate!
        true
      end

      def initialize(ast, rule_type: nil)
        @ast = ast
        @rule_type = rule_type
      end

      def validate!
        validate_root!
      end

      private

      # --------------------
      # Root must be boolean
      # --------------------
      def validate_root!
        unless @ast.is_a?(Hash) && (@ast.key?(:op) || @ast[:type] == :if)
          raise error("Rule must be a comparison expression (e.g. close('day',1) < open('day',1))")
        end

        if @ast[:type] == :if
          validate_conditional(@ast)
        else
          validate_binary(@ast)
        end
      end

      # --------------------
      # Binary validation
      # --------------------
      def validate_binary(node)
        op = node[:op]

        unless ALLOWED_OPERATORS.include?(op)
          raise error("Operator '#{op}' is not allowed")
        end

        validate_operand(node[:left])
        validate_operand(node[:right])
      end

      # --------------------
      # Operand validation
      # --------------------
      def validate_operand(node)
        case node
        when Hash
          if node[:type] == :if
            validate_conditional(node)
          elsif node.key?(:op)
            validate_binary(node)
          else
            validate_function(node)
          end
        when Numeric
          true
        else
          raise error("Invalid operand: #{node.inspect}")
        end
      end

      # --------------------
      # Conditional validation
      # --------------------
      def validate_conditional(node)
        validate_condition(node[:condition])
        validate_operand(node[:true_branch])
        validate_operand(node[:false_branch]) if node[:false_branch]
      end

      def validate_condition(node)
        unless node.is_a?(Hash) && node.key?(:op) && BOOLEAN_OPERATORS.include?(node[:op])
          raise error("if condition must be a comparison or logical expression (e.g. ltp() > 100)")
        end

        validate_binary(node)
      end

      # --------------------
      # Function validation
      # --------------------
      def validate_function(node)
        fn = node[:fn]

        unless TradingEngine::TechnicalIndicators::Registry.include?(fn)
          raise error("Function '#{fn}()' is not supported")
        end

        indicator_class = TradingEngine::TechnicalIndicators::Registry.class_for(fn)
        validate_rule_type_restriction(fn, indicator_class)
        validate_arguments(fn, node[:parameters], indicator_class)
      end

      # --------------------
      # Argument validation
      # --------------------
      def validate_arguments(fn, params = [], indicator_class)
        raise error("Unknown function '#{fn}()'") unless indicator_class

        fn_parameters = indicator_class.instance_method(:value).parameters
        req_fn_parameters = fn_parameters.select { |params_structure| params_structure[0] == :req }

        unless params.length.between?(req_fn_parameters.length, fn_parameters.length)
          raise error("Wrong number of arguments for '#{fn}()'")
        end

        if indicator_class.const_defined?(:ARGUMENT_LIST) &&
           indicator_class::ARGUMENT_LIST.any? { |arg| arg[:name] == :interval } &&
           params[0]
          validate_interval(fn, params[0])
        end
      end

      def validate_rule_type_restriction(fn, indicator_class)
        return unless indicator_class&.const_defined?(:ALLOWED_RULE_TYPES)

        allowed = indicator_class::ALLOWED_RULE_TYPES
        unless allowed.include?(@rule_type)
          raise error("Function '#{fn}()' is only allowed in #{allowed.map(&:to_s).join(' or ')} rules")
        end
      end

      def validate_interval(fn, interval)
        unless ALLOWED_INTERVALS.include?(interval)
          raise error("Invalid interval '#{interval}' for '#{fn}()'. Allowed: #{ALLOWED_INTERVALS.join(', ')}")
        end
      end

      def validate_offset(offset)
        unless offset.is_a?(Integer) && offset >= 0
          raise error("Offset must be a non-negative integer")
        end
      end

      def error(message)
        ValidationError.new(message)
      end
    end
  end
end
