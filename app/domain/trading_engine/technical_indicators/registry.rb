module TradingEngine
  module TechnicalIndicators
    class Registry
      INDICATOR_PATH = Rails.root.join("app/domain/trading_engine/technical_indicators")

      # Explicit class mapping to avoid constantize security risk
      INDICATOR_CLASSES = {}.freeze

      class << self
        def names
          @names ||= discover_names
        end

        def include?(name)
          names.include?(name.to_s)
        end

        def class_for(name)
          indicator_classes[name.to_s]
        end

        def editor_suggestions
          indicator_classes.filter_map { |_name, klass| klass.editor_metadata }
        end

        def reload!
          @names = discover_names
          @indicator_classes = nil
        end

        private

        def discover_names
          Dir.children(INDICATOR_PATH)
             .select { |f| f.end_with?(".rb") && ![ "base.rb", "registry.rb" ].include?(f) }
             .map { |f| File.basename(f, ".rb") }
             .sort
        end

        # Lazily build indicator classes map from discovered names
        # This avoids constantize by using a controlled mapping
        def indicator_classes
          @indicator_classes ||= build_indicator_classes
        end

        def build_indicator_classes
          names.each_with_object({}) do |name, hash|
            klass = safe_class_lookup(name)
            hash[name] = klass if klass
          end.freeze
        end

        # Safe class lookup that only allows classes within TradingEngine::TechnicalIndicators namespace
        def safe_class_lookup(name)
          class_name = name.camelize
          return nil unless class_name.match?(/\A[A-Z][A-Za-z0-9]*\z/)

          TradingEngine::TechnicalIndicators.const_get(class_name, false)
        rescue NameError
          nil
        end
      end
    end
  end
end
