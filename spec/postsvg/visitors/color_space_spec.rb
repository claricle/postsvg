# frozen_string_literal: true

require "spec_helper"

RSpec.describe Postsvg::Visitors::PsVisitor::Color do # rubocop:disable RSpec/SpecFilePathFormat
  let(:fill) { "newpath 0 0 moveto 20 0 lineto 20 20 lineto closepath fill" }

  def render(source)
    Postsvg::Renderer.call_with_ledger(Postscript::Source.parse(source))
  end

  it "renders the device colors in the color shading fixture" do
    fixture = File.expand_path("../../fixtures/ps2svg/new_tests/06_color_shading.ps", __dir__)
    svg, ledger = render(File.read(fixture))

    expect(svg).to include('fill="#00ff00"')
    expect(ledger.entries).to include(have_attributes(feature: "setcmykcolor", kind: :approximated))
  end

  it "clamps Indexed lookup indices and records no loss for an RGB palette" do
    svg, ledger = render("[/Indexed /DeviceRGB 1 <000000ff0000>] setcolorspace 5 setcolor #{fill}")

    expect(svg).to include('fill="#ff0000"')
    expect(ledger.entries).to be_empty
  end

  it "evaluates an Indexed lookup procedure in the base space" do
    svg, ledger = render("[/Indexed /DeviceRGB 1 { pop 0 1 0 }] setcolorspace 0 setcolor #{fill}")

    expect(svg).to include('fill="#00ff00"')
    expect(ledger.entries).to be_empty
  end

  it "restores the CMYK space after grestore" do
    svg, ledger = render(<<~PS)
      /DeviceCMYK setcolorspace
      gsave /DeviceGray setcolorspace 0.5 setcolor #{fill} grestore
      1 0 0 0 setcolor #{fill}
    PS

    expect(svg).to include('fill="#808080"', 'fill="#00ffff"')
    expect(ledger.entries).to contain_exactly(have_attributes(feature: "setcolor", kind: :approximated))
  end

  it "evaluates a Separation tint and records the named colorant" do
    svg, ledger = render("[/Separation /Spot /DeviceRGB { 0 0 }] setcolorspace 1 setcolor #{fill}")

    expect(svg).to include('fill="#ff0000"')
    expect(ledger.entries).to contain_exactly(
      have_attributes(kind: :approximated, detail: a_string_including("Separation Spot")),
    )
  end

  it "uses both DeviceN tint operands in the alternate space" do
    svg, ledger = render(<<~PS)
      [/DeviceN [/InkA /InkB] /DeviceRGB { 0 }] setcolorspace
      0.5 1 setcolor #{fill}
    PS

    expect(svg).to include('fill="#80ff00"')
    expect(ledger.entries).to contain_exactly(
      have_attributes(kind: :approximated, detail: a_string_including("DeviceN InkA, InkB")),
    )
  end

  it "deduplicates axial shadings and records no loss for RGB gradient stops" do
    shading = <<~PS
      << /ShadingType 2 /ColorSpace /DeviceRGB /Coords [0 0 100 0]
         /Function << /FunctionType 2 /C0 [1 0 0] /C1 [0 0 1] /N 1 >> >> shfill
    PS
    svg, ledger = render(shading * 2)

    expect(svg.scan("<linearGradient").length).to eq(1)
    expect(svg.scan('fill="url(#grad1)"').length).to eq(2)
    expect(svg).to include('gradientUnits="userSpaceOnUse"', 'x2="100"',
                           'offset="0" stop-color="#ff0000"', 'offset="1" stop-color="#0000ff"')
    expect(ledger.entries).to be_empty
  end

  it "preserves the two circle centers and radii of radial shadings" do
    svg, ledger = render(<<~PS)
      << /ShadingType 3 /ColorSpace /DeviceGray /Coords [12 15 4 20 25 40]
         /Function << /FunctionType 2 /C0 [0] /C1 [1] /N 1 >> >> shfill
    PS

    expect(svg).to include('<radialGradient id="grad1"', 'fr="4"',
                           'cx="20" cy="25" r="40"', 'fx="12" fy="15"', 'fill="url(#grad1)"')
    expect(ledger.entries).to be_empty
  end

  it "uses a shading pattern's gradient for the next fill" do
    svg, ledger = render(<<~PS)
      /Pattern setcolorspace
      << /PatternType 2 /Shading
         << /ShadingType 2 /ColorSpace /DeviceGray /Coords [0 0 20 0]
            /Function << /FunctionType 2 /C0 [0] /C1 [1] /N 1 >> >> >> setpattern
      #{fill}
    PS

    expect(svg).to include('<linearGradient id="grad1"', 'fill="url(#grad1)"')
    expect(ledger.entries).to be_empty
  end

  it "uses the first available stop as flat paint for an unsupported shading" do
    svg, ledger = render(<<~PS)
      << /ShadingType 4 /ColorSpace /DeviceRGB
         /Function << /C0 [0 1 0] >> >> shfill
    PS

    expect(svg).to include('fill="#00ff00"')
    expect(ledger.entries).to contain_exactly(
      have_attributes(kind: :approximated,
                      detail: "unsupported shading type 4: using first stop color"),
    )
  end

  it "uses the underlying color of an uncolored tiling pattern" do
    svg, ledger = render(<<~PS)
      [/Pattern /DeviceRGB] setcolorspace
      1 0 0 << /PatternType 1 /PaintType 2 >> setpattern
      #{fill}
    PS

    expect(svg).to include('fill="#ff0000"')
    expect(ledger.entries).to contain_exactly(
      have_attributes(kind: :approximated,
                      detail: "unsupported uncolored tiling pattern: using its underlying color"),
    )
  end

  it "retains the previous color for a colored tiling pattern" do
    svg, ledger = render("0 0 1 setrgbcolor /Pattern setcolorspace << /PatternType 1 /PaintType 1 >> setpattern #{fill}")

    expect(svg).to include('fill="#0000ff"')
    expect(ledger.entries).to contain_exactly(
      have_attributes(kind: :approximated,
                      detail: "unsupported colored tiling pattern: using current color"),
    )
  end

  it "uses initial black for a colored tiling pattern with no previous color" do
    svg, ledger = render("/Pattern setcolorspace << /PatternType 1 /PaintType 1 >> setpattern #{fill}")

    expect(svg).to include('fill="#000000"')
    expect(ledger.entries).to contain_exactly(have_attributes(kind: :approximated))
  end
end
