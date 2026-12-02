# frozen_string_literal: true

RSpec.describe Tether::Icons do
  it "names an icon class for a Terraform type and for a service" do
    expect(described_class.for_type("aws_sqs_queue")).to eq("icon i-sqs-queue")
    expect(described_class.for_service("sqs")).to eq("icon i-svc-sqs")
    expect([described_class.for_type("aws_unknown"), described_class.for_service("nope")]).to eq([nil, nil])
  end

  it "embeds only the icons a page uses" do
    css = described_class.css(%(<span class="icon i-sqs-queue"></span><span class="icon i-svc-sns"></span>))
    expect(css.lines.size).to eq(2)
    expect(css).to include(".i-sqs-queue { background-image: url(\"data:image/svg+xml;base64,")
    expect(css).not_to include("i-alb")
  end

  it "has a file for every icon it maps" do
    files = described_class::TYPES.values.uniq.map { |name| File.join(described_class::DIR, "#{name}.svg") }
    expect(files.reject { |file| File.exist?(file) }).to be_empty
  end
end
