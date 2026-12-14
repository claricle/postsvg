# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Coverage::PsOperatorCensus do
  subject(:census) { described_class.new }

  it "pins the handled and total registered operator counts" do
    expect([census.handlers.values.count(true), census.handlers.size]).to eq([120, 120])
  end

  it "counts executed operators, repeated procedure bodies, unknown hits and DSC names" do
    sample = census.measure(<<~PS)
      %%Title: Census
      %%Page: 1 1
      %%Page: 2 2
      % Ordinary comment
      /paint { newpath } def
      paint paint
      unsupported_census_operator
      showpage
      %%EOF
    PS

    expect(sample).to eq(
      operators: { "def" => 1, "paint" => 2, "newpath" => 2,
                   "unsupported_census_operator" => 1, "showpage" => 1 },
      unknown: { "unsupported_census_operator" => 1 },
      dsc: { "Title" => 1, "Page" => 2, "EOF" => 1 },
      error: nil,
    )
  end

  it "retains partial counts on failure and disables tracing afterward" do
    allow(Postsvg).to receive(:to_svg).and_wrap_original do |original, source|
      original.call(source)
      raise ArgumentError, "conversion failed"
    end
    sample = census.measure("newpath")
    expect(sample[:error]).to eq("ArgumentError")
    expect { Postsvg.to_svg("newpath") }.to raise_error(ArgumentError)
    expect(sample[:operators]).to eq("newpath" => 1)
  end

  it "includes nested PS and EPS fixtures in sorted order and continues after failures" do
    Dir.mktmpdir do |root|
      stub_const("#{described_class}::ROOT", root)
      directory = File.join(root, "spec/fixtures/ps2svg")
      FileUtils.mkdir_p(File.join(directory, "nested"))
      File.write(File.join(directory, "a.eps"), "newpath")
      File.write(File.join(directory, "nested/b.ps"), "showpage")
      File.write(File.join(directory, "ignored.svg"), "not PS")
      allow(Postsvg).to receive(:to_svg).with("newpath").and_raise(ArgumentError)
      allow(Postsvg).to receive(:to_svg).with("showpage").and_call_original

      samples = census.fixtures
      expect(samples.keys).to eq(%w[spec/fixtures/ps2svg/a.eps spec/fixtures/ps2svg/nested/b.ps])
      expect(samples.values.map { |sample| sample[:error] }).to eq(["ArgumentError", nil])
      expect(samples.values.last[:operators]).to eq("showpage" => 1)
    end
  end

  it "matches the generated report byte for byte on repeated runs" do
    expected = File.binread(File.join(described_class::ROOT, "docs/coverage/ps-operators.adoc"))
    expect(census.report).to eq(expected)
    expect(census.report).to eq(expected)
  end
end
