# frozen_string_literal: true

module Postsvg
  module Translation
    module Handlers
      class SvgHandler
        extend Shared

        def self.call(element, context)
          if element.transform.nil? || element.transform.empty?
            descend(element, context)
            return
          end

          context.emitter.emit(Model::Operators::GraphicsState::Gsave.new)
          emit_transform(element, context)
          descend(element, context)
          context.emitter.emit(Model::Operators::GraphicsState::Grestore.new)
        end

        # Walks an element's +children+ using the default registry.
        # Element base class guarantees the +children+ getter.
        def self.descend(element, context)
          element.children.each do |child|
            Postsvg::Translation::PsRenderer.default_registry.translate(child,
                                                                        context)
          end
        end
      end
    end
  end
end
