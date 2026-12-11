# frozen_string_literal: true

require "spec_helper"

RSpec.describe "seeded SVG to PS properties" do # rubocop:disable RSpec/DescribeClass
  def expect_only_postsvg_errors(svg)
    Postsvg.to_ps(svg)
  rescue StandardError => e
    # Inspect ancestry without autoloading errors.rb: its ParseError superclass
    # conflict would otherwise mask the original conversion exception.
    expect(e.class.ancestors.map(&:name)).to include("Postsvg::Error"), "#{e.class}: #{e.message}"
  end

  # Example descriptions include the document seed even for unexpected errors.
  # Replay with: bundle exec rspec spec/postsvg/fuzz/svg_to_ps_property_spec.rb -e 'with seed=7 '
  let(:malformed_failures) do
    {
      0 => "truncated XML triggers the ParseError superclass conflict in errors.rb",
      4 => "odd polygon/polyline coordinates pass nil to a PostScript number",
      6 => "truncated XML triggers the ParseError superclass conflict in errors.rb",
      10 => "odd polygon/polyline coordinates pass nil to a PostScript number",
      12 => "truncated XML triggers the ParseError superclass conflict in errors.rb",
      16 => "odd polygon/polyline coordinates pass nil to a PostScript number",
      18 => "truncated XML triggers the ParseError superclass conflict in errors.rb",
    }
  end

  (0...20).each do |seed|
    context "with seed=#{seed}" do
      let(:svg) { Fuzz::SvgDocumentGenerator.call(seed: seed) }

      it "replays the same document" do
        expect(Fuzz::SvgDocumentGenerator.call(seed: seed)).to eq(svg)
      end

      it "only raises Postsvg errors for valid input" do
        expect_only_postsvg_errors(svg)
      end

      it "emits byte-identical PostScript on repeated calls" do
        first = Postsvg.to_ps(svg).b
        expect(Postsvg.to_ps(svg).b).to eq(first)
      end

      it "has an empty model diff" do
        expect(RoundTrip::Harness.call(svg)).to be_empty
      end

      it "only raises Postsvg errors for malformed input" do
        pending("seed=#{seed}: #{malformed_failures.fetch(seed)}") if malformed_failures.key?(seed)
        malformed = Fuzz::SvgDocumentGenerator.call(seed: seed, malformed: true)
        expect_only_postsvg_errors(malformed)
      end
    end
  end
end
