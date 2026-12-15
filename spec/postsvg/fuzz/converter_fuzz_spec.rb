# frozen_string_literal: true

require "spec_helper"
require "timeout"

RSpec.describe ConverterFuzz do
  around do |example|
    Timeout.timeout(15) { example.run }
  end

  def expect_conversion(source, label)
    %i[to_svg to_svg_with_ledger].map do |entry|
      result = begin
        Postsvg.public_send(entry, source)
      rescue Postsvg::Error => e
        next e
      end
      if entry == :to_svg_with_ledger
        expect(result).to be_an(Array)
        expect(result.last).to be_a(Postsvg::Ledger)
        result = result.first
      end
      expect(result).to be_a(String).and include("<svg", "</svg>")
      result
    ensure
      warn "#{entry} #{label} source=#{source.inspect}" if $!
    end
  end

  it "reports the reproducer and propagates untyped failures" do
    allow(Postsvg).to receive(:to_svg_with_ledger).and_raise(TypeError, "unexpected")
    expect do
      expect_conversion("1 2 add", "seed=42 iteration=3")
    end.to raise_error(TypeError, "unexpected")
      .and output(/seed=42 iteration=3 source="1 2 add"/).to_stderr
  end

  it "renders seeded drawings consistently with and without a ledger" do
    described_class.each_program do |source, copies, label|
      svg, recorded = expect_conversion(source, label)
      context = "#{label} source=#{source.inspect}"
      expect(svg).to include("<path"), context
      expect(svg.scan(" l ").size).to eq(copies), context
      expect(recorded).to eq(svg), context
    end
  end

  it "returns SVG or a typed error for seeded arithmetic programs" do
    described_class.each_calculation do |source, label|
      expect_conversion(source, label)
    end
  end

  it "returns SVG or a typed error for fixed conversion examples" do
    ["0 0 moveto 1 1 lineto stroke", "1 0 div", "{"].each do |source|
      expect_conversion(source, "fixed")
    end
  end

  it "enforces the production execution budget across nested repeats" do
    expect { Postsvg.to_svg("10000 { 10000 { } repeat } repeat") }
      .to raise_error(Postsvg::SizeLimitError, "execution limit exceeded")
  end

  it "enforces the production operand limit before the execution budget" do
    expect { Postsvg.to_svg("256 { 256 { 1 } repeat } repeat 1") }
      .to raise_error(Postsvg::SizeLimitError, "operand stack limit exceeded")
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
