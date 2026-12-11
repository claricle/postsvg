# frozen_string_literal: true

require "spec_helper"

RSpec.describe "SVG to PS loss recording" do # rubocop:disable RSpec/DescribeClass
  def render_with_ledger(source)
    Postsvg::Translation::PsRenderer.call_with_ledger(Postsvg::Svg::Parser.call(source))
  end

  def svg(content)
    %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">#{content}</svg>)
  end

  it "records one approximation for the linear gradient's paint" do
    source = File.read(File.expand_path("../../fixtures/round_trip/gradient/linear.svg", __dir__))
    program, ledger = render_with_ledger(source)

    expect(ledger.to_h).to eq("entries" => [
                                { "direction" => "svg_to_ps", "feature" => "paint",
                                  "kind" => "approximated", "detail" => "fill url(#linear-paint): using current color" },
                              ])
    expect(Postsvg::Serializer.call(program)).to eq(Postsvg.to_ps(source))
  end

  it "records a dropped element while rendering its supported children" do
    program, ledger = render_with_ledger(svg('<switch><rect width="10" height="10"/></switch>'))

    expect(ledger.entries.map { |entry| [entry.feature, entry.kind] }).to eq([["switch", :dropped]])
    expect(program.body).to include(an_instance_of(Postscript::Model::Operators::Painting::Fill))
  end

  it "records the image marker as an approximation" do
    _program, ledger = render_with_ledger(svg('<image href="image.png" width="10" height="10"/>'))

    expect(ledger.entries.map { |entry| [entry.feature, entry.kind] }).to eq([["image", :approximated]])
  end

  it "records the estimated text bounds as an approximation" do
    _program, ledger = render_with_ledger(svg('<text x="10" y="20">Hello</text>'))

    expect(ledger.entries.map { |entry| [entry.feature, entry.kind] }).to eq([["text", :approximated]])
    expect(ledger.entries.first.detail).to eq("text bounds estimated without font metrics")
  end
end
