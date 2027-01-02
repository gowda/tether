# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"

RSpec.describe "script/compare_security_findings.rb" do
  def compare(scanner, base, proposed)
    base_path = File.join(tmp_dir, "base.json")
    pr_path = File.join(tmp_dir, "pr.json")
    File.write(base_path, JSON.generate(base))
    File.write(pr_path, JSON.generate(proposed))
    script = File.expand_path("../../script/compare_security_findings.rb", __dir__)
    Open3.capture3(RbConfig.ruby, script, scanner, base_path, pr_path)
  end

  def audit_report(*findings)
    results = findings.map do |name, id, version|
      { type: "unpatched_gem", gem: { name: name, version: version }, advisory: { id: id } }
    end
    { results: results }
  end

  def osv_report(*findings)
    packages = findings.map do |name, id, version|
      { package: { name: name, version: version, ecosystem: "npm" }, vulnerabilities: [{ id: id }] }
    end
    { results: packages.empty? ? [] : [{ source: { path: "/src/yarn.lock", type: "lockfile" }, packages: packages }] }
  end

  { "bundler-audit" => :audit_report, "osv" => :osv_report }.each do |scanner, report|
    context "with #{scanner} reports" do
      it "fails for a new package and advisory pair and prints both reports" do
        base = send(report, ["shared", "ID-1", "1.0"])
        pr = send(report, ["shared", "ID-1", "2.0"], ["new", "ID-1", "1.0"], ["shared", "ID-2", "1.0"])

        output, error, status = compare(scanner, base, pr)

        expect(status.exitstatus).to eq(1)
        expect(error).to be_empty
        expect(output.lines.map(&:strip)).to eq(
          ["All PR findings", "new ID-1", "shared ID-1", "shared ID-2", "New PR findings", "new ID-1", "shared ID-2"]
        )
      end

      it "passes when the PR removes findings" do
        base = send(report, ["removed", "ID-1", "1.0"])

        output, _error, status = compare(scanner, base, send(report))

        expect(status).to be_success
        expect(output).to include("New PR findings\n  None")
      end

      it "passes when both reports have the same findings" do
        findings = send(report, ["shared", "ID-1", "1.0"])

        output, _error, status = compare(scanner, findings, findings)

        expect(status).to be_success
        expect(output).to include("All PR findings\n  shared ID-1", "New PR findings\n  None")
      end
    end
  end
end
