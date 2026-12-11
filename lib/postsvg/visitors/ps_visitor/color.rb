# frozen_string_literal: true

module Postsvg
  module Visitors
    class PsVisitor
      # Color operator handlers. Each updates the current
      # GraphicsContext; the next paint operator reads the new colors.
      module Color
        DEVICE_COLORS = {
          "DeviceGray" => [:gray, 1],
          "DeviceRGB" => [:rgb, 3],
          "DeviceCMYK" => [:cmyk, 4],
        }.freeze

        def visit_setcolorspace(op, _ctx)
          space = color_operand(op.space)
          family = color_family(space)
          case family
          when *DEVICE_COLORS.keys
            set_paint(Postscript::Color::BLACK, color_space: space)
          else
            @graphics.update(color_space: space)
          end
        end

        def visit_setcolor(_op, _ctx)
          space = @graphics.current.color_space
          if color_family(space) == "Pattern"
            apply_pattern(@stack.pop, space)
          else
            set_paint(space_color(space, pop_components(space), "setcolor"))
          end
        end

        def visit_setpattern(op, _ctx)
          apply_pattern(color_operand(op.pattern), @graphics.current.color_space)
        end

        def visit_shfill(op, _ctx)
          shading = color_operand(op.shading)
          paint = shading_paint(shading, "shfill")
          ctx = @graphics.current
          bbox = color_numbers(shading_value(shading, "BBox"))
          d = @builder.shading_path(ctx.ctm, bbox: (bbox if bbox&.size == 4))
          transform = ctx.ctm.to_transform_string unless ctx.ctm.identity?
          @builder.open_group(transform: transform) if transform
          @builder.path(d: d, mode: :fill, color: paint,
                        clip_path_id: ctx.clip_paths.last)
          @builder.close_group if transform
        end

        def visit_setgray(op, _ctx)
          color = Postscript::Color.gray(op.gray.to_f)
          set_paint(color, color_space: "DeviceGray")
        end

        def visit_setrgbcolor(op, _ctx)
          color = Postscript::Color.rgb(op.red.to_f, op.green.to_f,
                                        op.blue.to_f)
          set_paint(color, color_space: "DeviceRGB")
        end

        def visit_setcmykcolor(op, _ctx)
          components = [op.cyan, op.magenta, op.yellow, op.key].map(&:to_f)
          color = device_color("DeviceCMYK", components, "setcmykcolor")
          set_paint(color, color_space: "DeviceCMYK")
        end

        def visit_sethsbcolor(op, _ctx)
          color = hsb_to_color(op.hue.to_f, op.saturation.to_f,
                               op.brightness.to_f)
          set_paint(color, color_space: "DeviceRGB")
        end

        private

        def set_paint(paint, **state)
          @graphics.update(fill_color: paint, stroke_color: paint, **state)
        end

        # Fixed operands occur both as literals and as fields on the node.
        # Computed operands are available only on the runtime stack.
        def color_operand(value)
          runtime = value.is_a?(Model::Literals::ArrayLiteral) ? value.elements : value
          return @stack.pop if value.is_a?(Model::Computed) || @stack.last.equal?(runtime)

          runtime
        end

        def color_array(value)
          case value
          when Model::Literals::ArrayLiteral then value.elements
          when Array then value
          end
        end

        def color_family(space)
          normalize_key(color_array(space)&.first || space)
        end

        def component_count(space)
          case color_family(space)
          when "Indexed", "Separation" then 1
          when "DeviceN" then color_array(color_array(space)&.at(1))&.length || 0
          else DEVICE_COLORS.fetch(color_family(space), [nil, 0]).last
          end
        end

        def pop_components(space)
          @stack.pop(component_count(space)).map { |value| numeric_value(value) }
        end

        def space_color(space, components, feature)
          family = color_family(space)
          case family
          when *DEVICE_COLORS.keys
            device_color(family, components, feature)
          when "Indexed"
            indexed_color(color_array(space), components.first, feature)
          when "Separation", "DeviceN"
            tint_color(color_array(space), components, feature)
          else
            unsupported_paint(feature, "color space #{family}", "black")
          end
        end

        def device_color(family, components, feature)
          method, arity = DEVICE_COLORS.fetch(family)
          if family == "DeviceCMYK"
            record_color_loss(feature, "DeviceCMYK: converting to sRGB")
          end
          values = Array.new(arity) { |index| components[index].to_f.clamp(0, 1) }
          Postscript::Color.public_send(method, *values)
        end

        def indexed_color(space, index, feature)
          _, base, limit, lookup = space
          index = index.to_i.clamp(0, [0, numeric_value(limit).to_i].max)
          count = component_count(base)
          values = indexed_components(lookup, index, count)
          return space_color(base, values, feature) if values&.length == count

          unsupported_paint(feature, "Indexed lookup", "black")
        end

        def indexed_components(lookup, index, count)
          bytes = string_value(lookup)
          return procedure_components(lookup, [index], count) unless bytes

          entry = bytes.byteslice(index * count, count)
          entry&.bytes&.map { |byte| byte / 255.0 }
        end

        def tint_color(space, components, feature)
          _, names, alternate, procedure = space
          names = (color_array(names) || [names]).map { |name| normalize_key(name) }
          if names.all?("None")
            @ledger.record(direction: :ps_to_svg, feature: feature,
                           kind: :dropped, detail: "#{color_family(space)} None: no paint")
            return nil
          end
          return Postscript::Color.gray(1 - components.first.to_f.clamp(0, 1)) if names == ["All"]

          values = procedure_components(procedure, components, component_count(alternate))
          label = "#{color_family(space)} #{names.join(', ')}"
          return unsupported_paint(feature, "tint transform for #{label}", "black") unless values

          record_color_loss(feature, "#{label}: using alternate color space")
          space_color(alternate, values, feature)
        end

        def procedure_components(procedure, inputs, count)
          return unless procedure.is_a?(Model::Literals::Procedure)

          evaluator = PsVisitor.new(builder: SvgBuilder.new)
          evaluator.stack.concat(inputs)
          evaluator.descend_into_procedure(procedure)
          result = evaluator.stack
          return unless evaluator.ledger.entries.empty?

          result if result.length == count && result.all? { |value| finite_component?(value) }
        rescue Postscript::RenderError, Postscript::ExitSignal, Postscript::QuitSignal
          nil
        end

        def finite_component?(value)
          value.is_a?(Numeric) && value.finite?
        end

        def apply_pattern(pattern, space)
          case numeric_value(shading_value(pattern, "PatternType"))
          when 2
            set_paint(shading_paint(shading_value(pattern, "Shading"), "setpattern"))
          when 1
            apply_tiling_pattern(pattern, space)
          else
            unsupported_paint("setpattern", "pattern", "current color")
          end
        end

        def apply_tiling_pattern(pattern, space)
          if numeric_value(shading_value(pattern, "PaintType")) == 2
            base = color_array(space)&.at(1)
            set_paint(space_color(base, pop_components(base), "setpattern"))
            record_color_loss(
              "setpattern", "unsupported uncolored tiling pattern: using its underlying color"
            )
          else
            unsupported_paint("setpattern", "colored tiling pattern", "current color")
          end
        end

        def shading_value(dictionary, key)
          case dictionary
          when Model::Literals::Dictionary, Hash then dictionary[key]
          end
        end

        def color_numbers(value)
          color_array(value)&.map { |number| numeric_value(number) }
        end

        def shading_paint(shading, feature)
          type = numeric_value(shading_value(shading, "ShadingType"))
          function = shading_value(shading, "Function")
          space = shading_value(shading, "ColorSpace")
          first = color_numbers(shading_value(function, "C0"))
          coords = color_numbers(shading_value(shading, "Coords"))
          if shading_gradient?(type, coords, function)
            exponent = shading_value(function, "N")
            if exponent && numeric_value(exponent) != 1
              record_color_loss(feature, "unsupported shading interpolation: using linear stops")
            end
            stops = shading_stops(space, first, function, feature)
            id = register_shading_gradient(type, coords, stops)
            return "url(##{id})"
          end

          label = "shading type #{type}"
          return unsupported_paint(feature, label, "current color") unless first && space

          record_color_loss(feature, "unsupported #{label}: using first stop color")
          space_color(space, first, feature)
        end

        def shading_gradient?(type, coords, function)
          return false unless numeric_value(shading_value(function, "FunctionType")) == 2

          case type
          when 2 then coords&.size == 4
          when 3 then radial_coordinates?(coords)
          else false
          end
        end

        def radial_coordinates?(coords)
          coords&.size == 6 && coords[2] >= 0 && coords[5].positive?
        end

        def shading_stops(space, first, function, feature)
          last = color_numbers(shading_value(function, "C1"))
          [{ offset: 0, color: space_color(space, first || [0], feature) },
           { offset: 1, color: space_color(space, last || [1], feature) }]
        end

        def register_shading_gradient(type, coords, stops)
          if type == 2
            x1, y1, x2, y2 = coords
            @builder.register_linear_gradient(stops: stops, x1: x1, y1: y1,
                                              x2: x2, y2: y2, user_space: true)
          else
            fx, fy, fr, cx, cy, r = coords
            @builder.register_radial_gradient(stops: stops, cx: cx, cy: cy, r: r,
                                              fx: fx, fy: fy, fr: fr, user_space: true)
          end
        end

        def unsupported_paint(feature, label, fallback)
          record_color_loss(feature, "unsupported #{label}: using #{fallback}")
          fallback == "black" ? Postscript::Color::BLACK : @graphics.current.fill_color
        end

        def record_color_loss(feature, detail)
          @ledger.record(direction: :ps_to_svg, feature: feature,
                         kind: :approximated, detail: detail)
        end

        # HSB to RGB. Standard algorithm.
        def hsb_to_color(h, s, v)
          h = h % 1.0
          i = (h * 6).floor
          f = (h * 6) - i
          p = v * (1 - s)
          q = v * (1 - (f * s))
          t = v * (1 - ((1 - f) * s))
          r, g, b =
            case (i % 6)
            when 0 then [v, t, p]
            when 1 then [q, v, p]
            when 2 then [p, v, t]
            when 3 then [p, q, v]
            when 4 then [t, p, v]
            else        [v, p, q]
            end
          Postscript::Color.rgb(r, g, b)
        end
      end
    end
  end
end
