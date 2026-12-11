# frozen_string_literal: true

require "spec_helper"

# Covers the visitor, renderer and public conversion entry point together.
RSpec.describe "PS to SVG loss recording" do # rubocop:disable RSpec/DescribeClass
  let(:source) do
    <<~PS
      %!PS-Adobe-3.0
      %%BoundingBox: 0 0 100 100
      mystery (A) true charpath (B) [1 2] xyshow (C) stringwidth
    PS
  end
  let(:program) { Postscript::Source.parse(source) }
  let(:expected_entries) do
    [
      { "direction" => "ps_to_svg", "feature" => "mystery",
        "kind" => "dropped", "detail" => "unhandled operator" },
      { "direction" => "ps_to_svg", "feature" => "charpath",
        "kind" => "dropped", "detail" => "requires font metrics" },
      { "direction" => "ps_to_svg", "feature" => "xyshow",
        "kind" => "dropped", "detail" => "not yet implemented" },
      { "direction" => "ps_to_svg", "feature" => "stringwidth",
        "kind" => "approximated",
        "detail" => "font metrics unavailable; using zero advance" },
    ]
  end

  it "returns ordered losses alongside the rendered SVG" do
    _svg, ledger = Postsvg::Renderer.call_with_ledger(program)

    expect(ledger).to be_a(Postsvg::Ledger)
    expect(ledger.to_h).to eq("entries" => expected_entries)
  end

  it "preserves the exact SVG produced before loss recording was added" do
    expected_svg = <<~SVG
      <?xml version="1.0" encoding="UTF-8"?>
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="100" height="100">
      <g transform="translate(0 100) scale(1 -1)">
      <!-- unhandled operator: mystery -->
      <!-- charpath: requires font metrics -->
      <!-- xyshow: not yet implemented -->
      </g>
      </svg>
    SVG
    svg, = Postsvg::Renderer.call_with_ledger(program)

    expect(svg).to eq(expected_svg)
    expect(Postsvg::Renderer.call(program)).to eq(expected_svg)
    expect(Postsvg.to_svg(source)).to eq(expected_svg)
  end

  it "uses a caller-provided ledger and preserves zero stringwidth advance" do
    ledger = Postsvg::Ledger.new
    visitor = Postsvg::Visitors::PsVisitor.new(
      builder: Postsvg::SvgBuilder.new, ledger: ledger,
    )
    visitor.visit_program(program)

    expect(visitor.ledger).to equal(ledger)
    expect(ledger.to_h).to eq("entries" => expected_entries)
    expect(visitor.stack.last(2)).to eq([0, 0])
  end

  it "creates an independent default ledger for each visitor" do
    first = Postsvg::Visitors::PsVisitor.new(builder: Postsvg::SvgBuilder.new)
    second = Postsvg::Visitors::PsVisitor.new(builder: Postsvg::SvgBuilder.new)
    first.visit_program(program)

    expect(first.ledger.entries.size).to eq(4)
    expect(second.ledger.entries).to be_empty
  end

  it "creates independent ledgers with deterministic serialization on each render" do
    first_svg, first = Postsvg::Renderer.call_with_ledger(program)
    second_svg, second = Postsvg::Renderer.call_with_ledger(program)

    expect(first).not_to equal(second)
    expect(first.to_yaml).to eq(second.to_yaml)
    expect(first_svg).to eq(second_svg)
  end

  it "records only executed losses and retains repeated occurrences" do
    conditional = Postscript::Source.parse(
      "false { ignored } if 2 { mystery } repeat",
    )
    _svg, ledger = Postsvg::Renderer.call_with_ledger(conditional)

    expect(ledger.entries.map(&:feature)).to eq(%w[mystery mystery])
  end

  it "returns an empty ledger for supported drawing operations" do
    drawing = Postscript::Source.parse("newpath 0 0 moveto 10 10 lineto stroke")
    options = Postsvg::Options.new(page_size: [50, 60])
    svg, ledger = Postsvg::Renderer.call_with_ledger(drawing, options)

    expect(ledger.entries).to be_empty
    expect(svg).to eq(Postsvg::Renderer.call(drawing, options))
    expect(svg).to include('viewBox="0 0 50 60"')
  end
end
