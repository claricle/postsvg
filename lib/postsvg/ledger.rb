# frozen_string_literal: true

require "yaml"

module Postsvg
  # Append-only loss records in execution order, including repeated losses.
  # Serialization uses plain strings, arrays and hashes for portable diffs.
  class Ledger
    Entry = Struct.new(:direction, :feature, :kind, :detail, keyword_init: true) do
      def initialize(direction:, feature:, kind:, detail:)
        unless %i[dropped approximated].include?(kind)
          raise ArgumentError, "kind must be :dropped or :approximated"
        end

        super(direction: direction.to_s.dup.freeze,
              feature: feature.to_s.dup.freeze,
              kind: kind,
              detail: detail.to_s.dup.freeze)
        freeze
      end

      def to_h
        { "direction" => direction, "feature" => feature,
          "kind" => kind.to_s, "detail" => detail }
      end
    end

    def initialize
      @entries = []
    end

    def record(direction:, feature:, kind:, detail:)
      entry = Entry.new(direction: direction, feature: feature,
                        kind: kind, detail: detail)
      @entries << entry
      entry
    end

    # A frozen snapshot prevents callers from removing or reordering records.
    def entries
      @entries.dup.freeze
    end

    def to_h
      { "entries" => @entries.map(&:to_h) }
    end

    def to_yaml
      YAML.dump(to_h)
    end
  end
end
