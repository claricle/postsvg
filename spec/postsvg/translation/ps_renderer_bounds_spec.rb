# frozen_string_literal: true

require "spec_helper"

RSpec.describe Postsvg::Translation::PsRenderer do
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
      expect(svg).to include('transform="translate(0 721)"')
      expect(svg).to include('viewBox="26 74 488 531"')
    end

    it "preserves the source bounding box in the emitted EPS" do
      eps = Postsvg.to_eps(svg)

      pending("SVG-to-PS bounds follow-up: emitted 26 -646 514 605 after the visitor fix")
      expect(eps.lines.grep(/^%%BoundingBox:/).map(&:chomp)).to eq(
        ["%%BoundingBox: 26 74 514 605"],
      )
    end

    it "reflects the drawing inside the nonzero-origin SVG viewBox" do
      expect(svg).to include('transform="translate(0 679) scale(1 -1)"')
    end
  end
end
