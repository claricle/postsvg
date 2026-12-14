# frozen_string_literal: true

require "spec_helper"

RSpec.describe Postsvg::Translation::PsRenderer do
  def translate(svg)
    Postsvg::Translation::PsRenderer.call(Postsvg::Svg::Parser.call(svg), eps: true)
  end

  it "keeps the viewport flip fixed when transformed text expands the bounds" do
    program = translate(<<~SVG)
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="10 20 100 100">
        <g transform="translate(30 200)">
          <g transform="scale(2)">
            <text x="0" y="0" font-size="20" transform="translate(5 10)">AB</text>
          </g>
        </g>
      </svg>
    SVG
    expect(program.body.find { |record| record.is_a?(Postscript::Model::Operators::Transformations::Translate) }.ty).to eq(140)
    expect(program.header.bounding_box).to eq([10, -90, 110, 120])

    visitor = Postsvg::Visitors::PsVisitor.new(builder: Postsvg::SvgBuilder.new)
    program.body.each do |record|
      break if record.is_a?(Postscript::Model::Operators::Font::Show)

      record.accept(visitor, nil)
    end
    expect(visitor.graphics.current.ctm.apply_point(0, 0)).to eq(x: 40, y: -80)
  end

  it "transforms all four corners and restores the ancestor transform for siblings" do
    program = translate(<<~SVG)
      <svg xmlns="http://www.w3.org/2000/svg">
        <g transform="matrix(1 1 -1 1 100 200)">
          <rect width="20" height="10"/>
        </g>
        <rect x="5" y="7" width="1" height="1"/>
      </svg>
    SVG
    expect(program.header.bounding_box).to eq([5, 7, 120, 230])
    expect(program.body.find { |record| record.is_a?(Postscript::Model::Operators::Transformations::Translate) }.ty).to eq(237)
  end

  it "uses the same nonzero origin when converting PostScript to SVG" do
    svg = Postsvg.to_svg("%!PS-Adobe-3.0\n%%BoundingBox: 10 20 110 120\n10 20 moveto 30 40 lineto stroke")
    expect(svg).to include("translate(0 140) scale(1 -1)")
    expect(translate(svg).header.bounding_box).to eq([10, 20, 110, 120])
  end

  context "with Vectory ps2eps img.ps" do
    # Copied unchanged from claricle/vectory spec/examples/ps2eps/img.ps.
    let(:source) { File.read(File.expand_path("../../fixtures/ps2eps/img.ps", __dir__)) }
    let(:svg) { Postsvg.to_svg(source) }

    it "passes the language-level guard without painting the fallback warning" do
      expect(svg).not_to include("This print job requires")
      expect(svg).not_to include("unhandled operator: where", "unhandled operator: languagelevel")
    end

    it "preserves the drawing's first edge" do
      expect(svg).to include('d="M 27 -603 L 513 -603"')
    end
  end
end
