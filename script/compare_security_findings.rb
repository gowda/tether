# frozen_string_literal: true

require "json"

def audit_findings(results)
  results.map do |result|
    case result.fetch("type")
    when "unpatched_gem"
      [result.fetch("gem").fetch("name"), result.fetch("advisory").fetch("id")]
    when "insecure_source"
      ["Insecure source", result.fetch("source")]
    else
      abort "Unknown bundler-audit finding type: #{result.fetch('type')}"
    end
  end
end

def osv_findings(results)
  results.flat_map do |result|
    result.fetch("packages").flat_map do |entry|
      package = entry.fetch("package")
      entry.fetch("vulnerabilities").map do |vulnerability|
        [package.fetch("name"), vulnerability.fetch("id")]
      end
    end
  end
end

def read_findings(scanner, report)
  results = JSON.parse(File.read(report)).fetch("results")
  case scanner
  when "bundler-audit" then audit_findings(results)
  when "osv" then osv_findings(results)
  end.uniq.sort
end

def print_findings(title, findings)
  puts title
  puts findings.empty? ? "  None" : findings.map { |finding| "  #{finding.join(' ')}" }
end

scanner, base_report, pr_report = ARGV
unless ARGV.size == 3 && %w[bundler-audit osv].include?(scanner)
  abort "Usage: ruby script/compare_security_findings.rb <bundler-audit|osv> <base.json> <pr.json>"
end

base_findings = read_findings(scanner, base_report)
pr_findings = read_findings(scanner, pr_report)
new_findings = pr_findings - base_findings
print_findings("All PR findings", pr_findings)
print_findings("New PR findings", new_findings)
exit(new_findings.empty?)
