# frozen_string_literal: true

require "spec_helper"
require "tempfile"

RSpec.describe "Text to path" do # rubocop:disable RSpec/DescribeClass
  let(:font_file) { fixture_path("fonts/postsvg-test.ttf") }
  let(:fonts) { { "PostsvgTest" => font_file } }

  def source(body)
    <<~PS
      %!PS-Adobe-3.0
      %%BoundingBox: 0 0 100 100
      /PostsvgTest findfont 20 scalefont setfont
      10 15 moveto
      #{body}
    PS
  end

  def render(body, font_map = fonts)
    Postsvg.to_svg_with_ledger(source(body), text: :path, fonts: font_map)
  end

  def outline(svg)
    svg[/<path d="([^"]+)"/, 1]
  end

  it "passes the renderer options to its visitor" do
    options = Postsvg::Options.new(text: :path, fonts: fonts)
    renderer = Postsvg::Renderer.new(Postscript::Source.parse(source("(A) show")), options)

    expect(renderer.visitor.options).to equal(options)
  end

  it "defaults to frozen text mode options for direct visitors" do
    visitor = Postsvg::Visitors::PsVisitor.new(builder: Postsvg::SvgBuilder.new)

    expect(visitor.options).to be_frozen
    expect(visitor.options.text).to eq(:text)
    expect(visitor.options.fonts).to be_empty
  end

  it "fills the same outline for show and charpath without recording a loss" do
    shown, show_ledger = render("(A) show")
    filled, charpath_ledger = render("(A) false charpath fill")

    expect(outline(shown)).to include("C 14 28.3333 18 28.3333 22 15 Z")
    expect(outline(shown)).to eq(outline(filled))
    expect(shown).not_to include("<text")
    expect(show_ledger.entries + charpath_ledger.entries).to be_empty
  end

  it "advances the current point and returns the scaled string width" do
    options = Postsvg::Options.new(text: :path, fonts: fonts)
    renderer = Postsvg::Renderer.new(
      Postscript::Source.parse(source("(A A) show currentpoint (A A) stringwidth")),
      options,
    )
    renderer.call

    expect(renderer.visitor.stack.last(4)).to eq([39.0, 15.0, 29.0, 0])
  end

  it "records one approximated loss when an unmapped font stays as text" do
    svg, ledger = render("(A) show", {})

    expect(svg).to eq(Postsvg.to_svg(source("(A) show")))
    expect(ledger.entries.map { |entry| [entry.feature, entry.kind, entry.detail] }).to eq(
      [["show", :approximated, "unsupported font PostsvgTest: no font mapping, text not converted to paths"]],
    )
  end

  {
    "discarded" => "(A) false charpath newpath",
    "used for clipping" => "(A) true charpath clip 0 0 moveto 100 0 lineto 100 100 lineto 0 100 lineto closepath fill",
  }.each do |use, body|
    it "drops an unresolved glyph outline when charpath is #{use} without painting text" do
      svg, ledger = render(body, {})

      expect(svg).to eq(Postsvg.to_svg(source(body)))
      expect(ledger.entries.map { |entry| [entry.feature, entry.kind, entry.detail] }).to eq(
        [["charpath", :dropped, "unsupported font PostsvgTest: no font mapping, glyph outlines dropped"]],
      )
    end
  end

  it "raises a Postsvg error naming a missing mapped font and its path" do
    missing = fixture_path("fonts/not-present.ttf")

    expect { render("(A) show", { "PostsvgTest" => missing }) }
      .to raise_error(Postsvg::Error, /PostsvgTest.*#{Regexp.escape(missing)}/)
  end

  [12, 100].each do |length|
    it "raises a Postsvg error naming a mapped font truncated to #{length} bytes and its path" do
      Tempfile.create(["postsvg-truncated-font", ".ttf"]) do |file|
        File.binwrite(file.path, File.binread(font_file, length))

        expect { render("(A) show", { "PostsvgTest" => file.path }) }
          .to raise_error(Postsvg::RenderError, /cannot read font "PostsvgTest" at #{Regexp.escape(file.path.inspect)}:/)
      end
    end
  end
end
