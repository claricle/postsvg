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
  end
end
