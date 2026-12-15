# frozen_string_literal: true

module Postsvg
  module Visitors
    class PsVisitor
      # Operators that operate on any collection (string, array,
      # dictionary). The visitor dispatches by +is_a?+ on the
      # operand at runtime.
      module Container
        class RuntimeArray < Array; end

        def visit_length(op, _ctx)
          return @stack << @stack.pop.dictionary.size if @stack.last.is_a?(Font::FontRef)

          operand = op.operand
          value =
            case operand
            when String then operand.length
            when Array then operand.length
            when Hash then operand.length
            when Model::Literals::StringLiteral then operand.value.length
            when Model::Literals::ArrayLiteral then operand.elements.length
            when Model::Literals::Dictionary then operand.entries.length
            when Model::Literals::HexLiteral then operand.value.length / 2
            else 0
            end
          @stack << value
        end

        def visit_get(op, _ctx)
          operand = op.operand
          key = op.key
          value =
            case operand
            when Hash
              operand[normalize_key(key)]
            when Array
              operand[key.to_i]
            when String
              operand.getbyte(key.to_i)
            when Model::Literals::Dictionary
              operand.entries[normalize_key(key)]
            when Model::Literals::ArrayLiteral
              operand.elements[key.to_i]
            when Model::Literals::StringLiteral
              operand.value.getbyte(key.to_i)
            end
          @stack << value
        end

        def visit_put(_op, _ctx)
          # PS put mutates in place. Our value objects are immutable.
          # Marked as a comment in the output so the gap is visible.
          @ledger.record(direction: :ps_to_svg, feature: "put",
                         kind: :dropped,
                         detail: "in-place mutation is not supported; the value is not stored")
          @builder.comment("put: in-place mutation not supported")
        end

        def visit_getinterval(op, _ctx)
          @stack << case op.operand
                    when String
                      op.operand[op.start, op.count]
                    when Array
                      op.operand[op.start, op.count]
                    when Model::Literals::StringLiteral
                      op.operand.value[op.start, op.count]
                    when Model::Literals::ArrayLiteral
                      op.operand.elements[op.start, op.count]
                    else
                      ""
                    end
        end

        def visit_putinterval(_op, _ctx)
          @ledger.record(direction: :ps_to_svg, feature: "putinterval",
                         kind: :dropped,
                         detail: "in-place mutation is not supported; the substring is not stored")
          @builder.comment("putinterval: in-place mutation not supported")
        end

        def visit_forall(op, _ctx)
          return unless op.body.is_a?(Model::Literals::Procedure)

          if @stack[-2].is_a?(Font::FontRef) && font_copy_procedure?(@stack.last)
            font, = @stack.pop(2)
            # Expose the new name in /NewF /Base findfont ... definefont.
            @stack.pop if font_literal_on_stack?(font.literal)
            # The modeled font dictionary has only these two entries, no FID.
            @dict_stack.last.update(font.dictionary)
            return
          end

          case op.collection
          when Array
            op.collection.each do |item|
              @stack << item
              op.body.body.each { |node| node.accept(self, nil) }
            end
          when Hash
            op.collection.each do |key, value|
              @stack << value
              @stack << key
              op.body.body.each { |node| node.accept(self, nil) }
            end
          when String
            op.collection.each_byte do |byte|
              @stack << byte
              op.body.body.each { |node| node.accept(self, nil) }
            end
          end
        end

        def visit_new_array
          size = pop_number.to_i
          raise RenderError, "array: invalid size" if size.negative?

          @stack << RuntimeArray.new(size)
        end

        def visit_astore(op, _ctx)
          array = @stack.last
          if array.is_a?(Array)
            raise StackUnderflowError, "astore: not enough values" if @stack.size <= array.size

            @stack.pop
            values = @stack.pop(array.size)
            @stack << (array.frozen? ? values : array.replace(values))
          else
            @stack << (op.array.is_a?(Array) ? op.array : [])
          end
        end

        def visit_search(op, _ctx)
          haystack = string_value(op.target)
          needle = string_value(op.pattern)
          if haystack && needle && (idx = haystack.index(needle))
            post = haystack[(idx + needle.length)..]
            @stack << post
            @stack << needle
            @stack << haystack[0, idx]
            @stack << true
          else
            @stack << haystack
            @stack << false
          end
        end

        def visit_anchorsearch(op, _ctx)
          haystack = string_value(op.target)
          needle = string_value(op.pattern)
          if haystack && needle && haystack.start_with?(needle)
            @stack << haystack[needle.length..]
            @stack << needle
            @stack << true
          else
            @stack << haystack
            @stack << false
          end
        end

        def visit_token(op, _ctx)
          text = string_value(op.target)
          return @stack << false unless text

          # PS token splits on whitespace and parses the next token.
          if (match = text.match(/\A\s*(-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)/))
            @stack << match[1].to_f
            @stack << text[match[0].length..]
            @stack << true
          else
            @stack << false
          end
        end

        def visit_string(op, _ctx)
          @stack << ("\0" * op.count.to_i)
        end

        def visit_cvs(op, _ctx)
          text =
            case op.value
            when Numeric then op.value.to_s
            when String then op.value
            when Model::Literals::StringLiteral then op.value.value
            when Model::Literals::Name then op.value.value
            else op.value.to_s
            end
          @stack << text
        end
        # normalize_key and string_value are provided by PsVisitor::Common.
      end
    end
  end
end
