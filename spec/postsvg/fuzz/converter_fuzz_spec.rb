# frozen_string_literal: true

require "spec_helper"
require "timeout"

RSpec.describe ConverterFuzz do
  around do |example|
    Timeout.timeout(15) { example.run }
  end

  it "renders seeded drawings consistently with and without a ledger" do
    described_class.each_program do |source, copies, label|
      svg = Postsvg.to_svg(source)
      recorded, ledger = Postsvg.to_svg_with_ledger(source)
      expect(svg).to include("<svg", "</svg>", "<path"), label
      expect(svg.scan(" l ").size).to eq(copies), label
      expect(recorded).to eq(svg), label
      expect(ledger).to be_a(Postsvg::Ledger), label
    end
  end

  it "returns SVG or a typed error for fixed conversion examples" do
    entries = %i[to_svg to_svg_with_ledger]
    ["0 0 moveto 1 1 lineto stroke", "1 0 div", "{"].each do |source|
      entries.each do |entry|
        result = Postsvg.public_send(entry, source)
        svg = entry == :to_svg ? result : result.first
        expect(svg).to be_a(String).and include("<svg", "</svg>")
      rescue Postsvg::Error
        next
      end
    end
  end

  it "allows an early exit before the repeat limit" do
    expect(Postsvg.to_svg("10001 { exit } repeat")).to include("</svg>")
  end

  it "bounds the operand stack during collection iteration" do
    stub_const("Postsvg::Visitors::PsVisitor::MAX_OPERANDS", 3)
    expect { Postsvg.to_svg("(abcd) { } forall") }
      .to raise_error(Postsvg::SizeLimitError, /operand/)
  end

  it "rejects an exit outside a loop" do
    expect { Postsvg.to_svg("exit") }.to raise_error(Postsvg::RenderError, /exit/)
  end

  it "keeps exit local to the innermost loop" do
    svg = Postsvg.to_svg("2 { { exit } loop 1 2 moveto stroke } repeat")
    expect(svg.scan("<path").size).to eq(2)
  end

  it "bounds nested procedure execution" do
    stub_const("Postsvg::Visitors::PsVisitor::MAX_RECURSION", 2)
    expect { Postsvg.to_svg("{ { { 1 } exec } exec } exec") }
      .to raise_error(Postsvg::RecursionLimitError)
  end

  it "bounds the runtime stack inside procedures" do
    stub_const("Postsvg::Visitors::PsVisitor::MAX_OPERANDS", 8)
    expect { Postsvg.to_svg("9 { 1 } repeat") }
      .to raise_error(Postsvg::SizeLimitError, /operand/)
  end

  it "shares the execution budget across nested repeats" do
    stub_const("Postsvg::Visitors::PsVisitor::MAX_STEPS", 20)
    expect { Postsvg.to_svg("5 { 5 { } repeat } repeat") }
      .to raise_error(Postsvg::SizeLimitError, /execution/)
  end

  ["{ } loop", "10000 1 add { } repeat", "1 1 10001 { pop } for"].each do |source|
    it "reports the iteration limit for #{source}" do
      expect { Postsvg.to_svg(source) }.to raise_error(Postsvg::SizeLimitError, /iteration/)
    end
  end
end
