# frozen_string_literal: true

require "spec_helper"

RSpec.describe Postsvg::Ledger do
  subject(:ledger) { described_class.new }

  let(:attributes) do
    { direction: :ps_to_svg, feature: "charpath", kind: :dropped,
      detail: "requires font metrics" }
  end
  let(:serialized_entry) do
    { "direction" => "ps_to_svg", "feature" => "charpath",
      "kind" => "dropped", "detail" => "requires font metrics" }
  end

  it "starts empty" do
    expect(ledger.entries).to eq([])
    expect(ledger.to_h).to eq("entries" => [])
  end

  it "keeps repeated entries in insertion order" do
    first = ledger.record(**attributes)
    second = ledger.record(**attributes, feature: "xyshow")
    third = ledger.record(**attributes)

    expect(ledger.entries).to eq([first, second, third])
  end

  it "returns frozen entry records" do
    entry = ledger.record(**attributes)

    expect(entry).to be_a(described_class::Entry)
    expect(entry).to be_frozen
    expect(entry.kind).to eq(:dropped)
    expect { entry.kind = :approximated }.to raise_error(FrozenError)
  end

  it "copies and freezes text fields without freezing the caller's strings" do
    direction = +"ps_to_svg"
    feature = +"charpath"
    detail = +"requires font metrics"
    entry = ledger.record(direction: direction, feature: feature,
                          kind: :dropped, detail: detail)
    [direction, feature, detail].each { |value| value.replace("changed") }

    expect(entry.to_h).to eq(serialized_entry)
    expect([entry.direction, entry.feature, entry.detail]).to all(be_frozen)
  end

  it "exposes a frozen snapshot while allowing further appends" do
    first = ledger.record(**attributes)
    snapshot = ledger.entries
    second = ledger.record(**attributes)

    expect { snapshot.clear }.to raise_error(FrozenError)
    expect(snapshot).to eq([first])
    expect(ledger.entries).to eq([first, second])
  end

  it "rejects invalid kinds without appending an entry" do
    expect do
      ledger.record(**attributes, kind: :ignored)
    end.to raise_error(ArgumentError, "kind must be :dropped or :approximated")
    expect(ledger.entries).to be_empty
  end

  it "serializes both kinds as plain hashes and safely loadable YAML" do
    ledger.record(**attributes)
    ledger.record(**attributes, kind: :approximated)
    expected = { "entries" => [serialized_entry,
                               serialized_entry.merge("kind" => "approximated")] }

    expect(ledger.to_h).to eq(expected)
    expect(YAML.safe_load(ledger.to_yaml)).to eq(expected)
  end

  it "produces byte-identical YAML for the same sequence of losses" do
    other = described_class.new
    [ledger, other].each do |collector|
      collector.record(**attributes)
      collector.record(**attributes, feature: "xyshow")
    end

    expect(ledger.to_yaml).to eq(other.to_yaml)
  end

  it "does not expose its storage through serialization" do
    ledger.record(**attributes)
    hash = ledger.to_h
    hash.fetch("entries").first["kind"] = "changed"
    hash.fetch("entries").clear

    expect(ledger.to_h).to eq("entries" => [serialized_entry])
  end
end
