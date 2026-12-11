# frozen_string_literal: true

require "spec_helper"
require "open3"

RSpec.describe Postsvg::Translation::Handlers::TextHandler do
  it "stays within the configured perceived complexity limit" do
    root = File.expand_path("../../../..", __dir__)
    output, status = Open3.capture2e(
      "bundle", "exec", "rubocop", "--only", "Metrics/PerceivedComplexity",
      "lib/postsvg/translation/handlers/text_handler.rb", chdir: root
    )

    expect(status.success?).to be(true), output
  end
end
