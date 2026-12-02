# AGENTS.md

## Product rules

These rules define what Tether does for a workspace. The code alone does not show them.

- Tether must not change AWS. Each workspace grants Tether only the AWS `ReadOnlyAccess` policy.
- Drift detection stays off. Tenant Terraform must not run in the app's worker. `docs/drift-runner.md` describes the isolated runner that must exist first.
- Each workspace uses the subdomain `<slug>.<host>`. Tether follows the Sentry model, which isolates each workspace at its own host.
- Tether is multi-tenant, and each workspace is a tenant. All workspaces share one database, so scope every query to the current workspace.
- Do not store static AWS credentials. Assume the `TetherReadOnly` role with the external ID of the account. Tether is a hosted service, so it holds no long-lived credentials.
- Do not use personal access tokens for GitHub. Use the GitHub App. Tether is a hosted service, so it uses short-lived GitHub App tokens and no long-lived credentials.
- Sign-in supports Google Workspace only. Google names the Workspace domain of each account, and Tether matches that domain to the SSO domains of the workspace.

## Stack

These rules keep the stack small. The `Gemfile` and `package.json` show the rest.

- The app is Rails with Hotwire.
- Meet each JavaScript need with Hotwire (Turbo and Stimulus). The app does not need a separate front-end framework.
- If Hotwire cannot meet a need, write unobtrusive JavaScript.
- Solid Queue runs the background jobs on PostgreSQL. Do not add Redis, because Amazon ElastiCache costs too much.
- `lib/tether` is plain Ruby. It must not depend on Rails, because the command-line tool in `bin/tether` uses `lib/tether`.
- Keep the command-line tool working. It stays until the app covers it.

## Layout

These rules tell you where code goes and which paths must not move.

- Controllers stay thin. Put logic in `app/services`.
- A method goes in `app/helpers` only when all of these hold:
  - It is presentation only. It turns plain values into text or one small tag. It runs no query, applies no domain rule and reads no controller state.
  - It is called inline, inside another expression or in a loop over many rows, where a partial would be awkward and slow.
  - Several views use it.
  - It needs the view, such as `tag`, `image_tag`, `number_to_currency` or `time_ago_in_words`.
- Put a query or a domain rule in a model or in `app/services`. Render a block of markup with a partial. Keep code that one view uses in that view.
- Every job must be idempotent.
- The read-only role template is `config/cloudformation/tether-read-only.yml`.
- Do not rename or move the role template. Deployments fetch it by this path.
- Do not add deployment code. Deployment lives in a separate private repository.

## Tests

These rules keep the specs fast and free of AWS access.

- Each change must have specs.
- Specs must not call AWS. Use fixtures and stubbed clients. CI has no AWS credentials.
- Request specs must use the helpers in `spec/support/tenant_helpers.rb`.

## Checks

A change is complete only when each of these checks passes.

- `bundle exec rspec` must pass.
- `bundle exec rubocop` must pass.
- `bin/brakeman --no-pager` must report no warnings.
- `bin/bundler-audit check --update` must report no advisories.
- OSV-Scanner on `yarn.lock` must report no vulnerabilities.
- Semgrep with the `p/javascript` rules must report no findings.

## Release

A release is a Docker image that a version tag publishes.

- A tag `vX.Y.Z` publishes the image `ghcr.io/gowda/tether:X.Y.Z`.
- Do not push tags. The maintainer pushes them, because each tag publishes an image.
- Do not commit secrets, state files, local configuration or the names of real companies. The repository is public.

## Documentation

- Write `AGENTS.md` according to the [writing rules for AGENTS.md](#agentsmd).
- Write `README.md` and every file under `docs/` according to the
  [writing rules for README.md and docs](#readmemd-and-docs).

## Writing rules

These rules apply to new text and to every rewrite. A rewrite keeps every rule
and every fact that the code and the configuration do not show. It can leave out
a fact that the code or the configuration shows. It does not change meaning or
add a rule.

### AGENTS.md

`AGENTS.md` follows ASD-STE100, Issue 9 (Simplified Technical English). The STE
dictionary does not apply. The technical names and verbs of this repository keep
their own meanings.

- Open a section with at most two sentences that state its purpose.
- Write rules, steps and constraints as bullet lists, with one rule for each
  bullet. Do not write a rule inside a paragraph.
- Write one instruction in each sentence.
- A procedural sentence has at most 20 words. A descriptive sentence has at most
  25 words.
- Use the imperative or the simple present, in the active voice. Keep every
  article.
- Use only these modal forms: `must`, `must not`, `do not`, `can` and
  `is permitted`. Do not write should, may, might, never, forbidden, disallowed
  or prohibited.
- Do not use slash alternatives. Write "create or reuse", not "create/reuse".
- Use at most three words in a noun cluster. Unpack a longer cluster with "of",
  "for" or "that".
- Do not use em dashes, semicolons, "e.g.", "i.e." or "etc.".
- Use parentheses only for a path or a cross-reference.
- Put the condition before the instruction: "If X, do Y."
- Use one term for each concept in a file.
- Write a constraint only if the code cannot show it. Give the reason for each
  constraint.

### README.md and docs

The reader of `README.md` and of each file under `docs/` is a person who has not
seen the project before. These files use prose paragraphs, not lists of rules.

#### Reader and scope

- Do not write a rule for an agent in `README.md`. Link to `AGENTS.md` instead.
- Keep `README.md` to about 600 words. Code blocks, tables and headings do not
  count.
- If a subject needs more space, move it to a file under `docs/`. Link to that
  file with one sentence that names the question the file answers.
- State a fact in one file only. If a second file needs the fact, link to the
  first file.

#### Opening

- The first heading is the name of the project.
- The first paragraph has one or two sentences. It states what the project is,
  who uses it and why it exists.
- Do not put a version number, a badge or a command in the first paragraph.
- Show the project early, with a screenshot, an example or a table.
- A screenshot or an example uses invented data only.

#### Voice

- Write prose paragraphs. Address the reader as "you". Contractions are
  permitted.
- A paragraph has at most five sentences.
- Use a bullet list only for a real list: steps, options, links, files or
  limits.
- If a behaviour can surprise the reader, name what the reader experiences.
  Explain the reason.
- Call an estimate an estimate.
- Do not write sales language. Do not write "simply", "just", "easy" or
  "powerful".

#### Structure

A README follows the path of its reader, not a fixed list of sections. The
repository chooses the headings and the sections.

- The README has three parts, in this order: orientation, use and change.
- Orientation tells the reader what the project is and why it exists.
- Use shows how the reader puts the project to work: a first result for a tool
  or a library, or how a service connects to it.
- Change prepares a person who will change the code. It links to `AGENTS.md`.
- Omit a part only if the project has no content for it.

Each README also does these things, in the part where they fit:

- State the difference that the project makes, with one concrete case. Show the
  result with the project and the result without it.
- Link to working code in this repository or in another one. Do not copy that
  code into the text.
- If the README has an example and steps, the steps use the same example. The
  last step names the result that the reader sees.
- If the README has steps, write them as a numbered list. Put each command in a
  fenced code block.
- Each command works on a fresh clone. The author runs each command before the
  commit. A reviewer runs each command again.
- If a reader can expect a capability that the project does not have, state the
  limit.

#### Sentences

- Use one word for each meaning in the whole file.
- Write one instruction in each step. A step is in the imperative.
- Use the active voice.
- A sentence has at most 25 words.
- Put the condition before the instruction: "If X, do Y."
- Write the exact name of each command, path, setting and UI element. Put a
  command, a path and a setting in code formatting. Put a UI element in bold.
- Explain a term at its first use. Check the explanation against the code or
  against the documentation of the vendor.
- A pronoun refers to the nearest noun before it. If that is not clear, repeat
  the noun.
- Do not write "e.g.", "i.e." or "etc.". Do not write a slash alternative.

#### Files under docs

- A file under `docs/` covers one subject. Its first paragraph states the
  subject and the reader.
- The word limit of `README.md` does not apply.
- A reference list is permitted. Open the list with a paragraph that explains
  the purpose of the list.
- Every other rule of this section applies.

#### Review

- Read the file as a person who does not know the project. Each term must be
  explained or linked.
- Check that the README has the three parts and does the things listed under
  [structure](#structure). Do not check the names or the order of headings.
- Run each command of the README on a fresh clone.
- Follow each link.
- Count the words of `README.md`.
- Check each statement about the behaviour of the project against the code.
- Compare a rewrite with the text before it. Each fact of the old text must be
  in the new text, in a file under `docs/`, or in the code or the configuration.
