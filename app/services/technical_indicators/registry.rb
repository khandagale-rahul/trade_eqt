module TechnicalIndicators
  class Registry
    INDICATOR_PATH = Rails.root.join("app/services/technical_indicators")

    class << self
      def names
        @names ||= discover_names
      end

      def include?(name)
        names.include?(name.to_s)
      end

      def class_for(name)
        "TechnicalIndicators::#{name.camelize}".constantize
      rescue NameError
        nil
      end

      def reload!
        @names = discover_names
      end

      private

      def discover_names
        Dir.children(INDICATOR_PATH)
           .select { |f| f.end_with?(".rb") && ![ "base.rb", "registry.rb" ].include?(f) }
           .map { |f| File.basename(f, ".rb") }
           .sort
      end
    end
  end
end
