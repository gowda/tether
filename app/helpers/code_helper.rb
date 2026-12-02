# Code and commits: copyable blocks, numbered lines, links to blocks on
# GitHub and commit cards.
module CodeHelper
  # Text in a block with a button that copies it.
  def code_block(text)
    tag.div(class: "code-block", data: { controller: "copy" }) do
      safe_join([copy_button, tag.div(tag.pre(text, data: { copy_target: "source" }), class: "code")])
    end
  end

  def copy_button
    copy_icon = stroke_icon("icon-copy", tag.rect(x: 9, y: 9, width: 12, height: 12, rx: 2),
                            tag.path(d: "M5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1"))
    copied_icon = stroke_icon("icon-copied", tag.path(d: "M2 12l5 5L18 6"), tag.path(d: "M12 16l1 1L22 7"))
    label = tag.span("Copy", data: { copy_target: "label" }, "aria-live": "polite")
    tag.button(safe_join([copy_icon, copied_icon, label]),
               type: "button", class: "btn copy-btn", data: { copy_target: "button", action: "copy#copy" })
  end

  def numbered_code(code, first_line)
    lines = code.to_s.lines.each_with_index.map do |line, i|
      safe_join([tag.span(first_line.to_i + i, class: "ln"), line])
    end
    tag.pre(safe_join(lines))
  end

  # The block's lines on GitHub, at the commit that was read when known, so
  # the link keeps pointing at the same lines after the branch moves on.
  def github_blob_url(github, block)
    return unless github && block

    ref = block["sha"].presence || block["branch"]
    "https://github.com/#{github}/blob/#{ref}/#{block['path']}#L#{block['first_line']}-L#{block['last_line']}"
  end

  def mapping_block(mapping)
    mapping.attributes.slice("branch", "path", "first_line", "last_line").merge("sha" => mapping.commit["sha"])
  end

  # "infra/main.tf · lines 3–9 · aws_x.y", linked to those lines on GitHub.
  def block_location(github, block, address)
    text = safe_join([block["path"], " · lines #{block['first_line']}–#{block['last_line']} · ", tag.code(address)])
    url = github_blob_url(github, block)
    url ? link_to(text, url, target: "_blank", rel: "noopener") : text
  end

  def github_commit_url(github, sha)
    "https://github.com/#{github}/commit/#{sha}" if github && sha
  end

  # A short SHA that shows the commit in a card on hover, focus or click.
  # commit holds sha, and subject, author and authored_at when known.
  def commit_card(repository, commit)
    sha = commit["sha"].to_s
    id = "commit-#{sha[0, 12]}-#{SecureRandom.hex(3)}"
    card = tag.span(tag.span(commit_card_body(repository, commit), class: "hovercard-body"),
                    id: id, role: "tooltip", class: "hovercard")
    tag.span(class: "commit-ref") do
      safe_join([tag.button(short_sha(sha), type: "button", class: "commit-sha", "aria-describedby": id), card])
    end
  end

  def commit_card_body(repository, commit)
    sha = commit["sha"].to_s
    url = github_commit_url(repository&.github, sha)
    parts = [
      (tag.b(commit["subject"], class: "hovercard-title") if commit["subject"].present?),
      tag.span(safe_join([repository&.name, tag.code(short_sha(sha))].compact, " · "), class: "muted"),
      commit_byline(commit),
      (new_tab_link("View on GitHub", url) if url)
    ]
    safe_join(parts.compact)
  end

  # "author · about 3 hours ago", or nil when neither is known.
  def commit_byline(commit)
    authored = commit["authored_at"].presence
    byline = [commit["author"], (local_time(Time.zone.parse(authored)) if authored)].compact
    tag.span(safe_join(byline, " · ")) if byline.any?
  end

  # "about 3 hours ago", with the exact time in the reader's time zone on hover.
  def local_time(time)
    title = time.utc.strftime("%-d %b %Y, %H:%M UTC")
    tag.time("#{time_ago_in_words(time)} ago", datetime: time.iso8601, title: title, data: { controller: "local-time" })
  end

  def short_sha(sha)
    sha.to_s[0, 7]
  end
end
