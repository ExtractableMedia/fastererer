# Local Review: Reviewer Briefs

Each reviewer reads the section named after it, after `reviewer-rules.md`. The briefs say where to
look; the rules say how to report. Check a claim here against the code before relying on it in a
finding, and report a claim that no longer holds.

## code-best-practices-reviewer

- **Code organization** — Separation of concerns, single responsibility, abstraction levels
- **Naming and clarity** — Self-documenting code and clear intent, plus the names you own under
  Names
- **DRY violations** — Duplicated logic worth extracting
- **Complexity** — Overly complex conditionals, deep nesting, methods that do too much
- **Error handling** — Narrow rescues, no swallowed errors, edge cases covered
- **Project conventions** — `CLAUDE.md` in full, its comment and line-wrapping rules included, and
  the conventions brief when the prompt carries one

## ruby-expert

Your agent definition describes this codebase, so apply it. A `general-purpose` agent standing in
for you reads `.claude/agents/ruby-expert.md` first. In a review, look hardest at:

- **Prism traversal** — `Prism::Visitor` descends by default, and an override that omits `super`
  stops there. Every `AnalyzerVisitor` hook must call `super`, or offenses nested below it are lost.
  `ProcCallVisitor` omits it on purpose at scopes where the block parameter is unbound.
- **Output formats** — Other programs read the JSON and `rdjsonl` formats, and the Actions runner
  parses the `github` annotation line. A renamed or dropped field is a breaking change, and so is a
  change to that line's syntax, property names or leading rule key. Rewording a rule's description
  is not. A changed exit status is breaking too: 1 for offenses, 2 for a usage error or a missing
  path. Diagnostics go to stderr so stdout holds only the document.

## security-reviewer

This is a command-line tool that parses **untrusted Ruby source**, not a web application:

- **Untrusted input** — The analyzer must never `eval`, `require` or otherwise execute the source it
  inspects
- **Denial of service** — `Prism::Visitor` descends recursively, so deeply nested source can exhaust
  the stack; `FileTraverser` rescues `SystemStackError`. No regular expression runs over scanned
  source today, since Prism does all lexing, so raise ReDoS only when a change adds one.
- **Filesystem and configuration trust** — Path traversal, glob metacharacters and symlinks when
  resolving target files. `Config` ascends from the working directory to the filesystem root looking
  for `.fastererer.yml`, so a file outside the project can silently govern a run. `ConfigLoader`
  checks each `exclude_paths` entry for type, null bytes and brace combinations, but not for where
  it points, and a notice appears only when excludes cover every file, so partial masking is silent.
- **Command and argument injection** — Shelling out with unsanitized paths or arguments
- **Information exposure** — Environment values, file contents or absolute paths in errors
- **Output injection** — Paths and Prism error messages come from the scanned checkout, in the
  encoding of the locale or of the scanned file. `Utf8.convert` makes each one valid UTF-8, and must
  run before two are joined, since Ruby raises on mixed encodings. `Sanitizer#sanitize` converts
  too, then escapes bidirectional controls, every control character except tab and the CI log
  markers (`##[`, `##vso[`, `##teamcity[` and a leading `::`). Each such value must pass through it
  before reaching a terminal, in text output and in the diagnostics every format writes to stderr.
  That holds outside the formatters too: any class that prints one includes `Sanitizer`, as
  `ConfigReport` and `Installer` do. In the JSON formats, `ascii_only` escapes everything outside
  ASCII, which leaves only DEL raw. `escape_hash_markers` then escapes the `#` markers, so every
  document or record a formatter generates must pass through it. The MCP tools skip it, since their
  output goes to a client and not a CI log. `JSON` raises on invalid UTF-8, so any new scanned value
  in a document needs `Utf8.convert`, as `Finding.from` does for the path.
- **MCP server** — The client names the `path` to scan, so a pipe or device must be refused before
  it is read. Stdout carries the protocol, so diagnostics go to stderr. Error text passes through
  `error_text`, which sanitizes and shortens it.
- **Supply chain** — `rubygems_mfa_required`, locked versions, no unexpected runtime dependency, and
  workflow changes that widen a token's permissions or unpin an action

## test-suite-architect

Read `spec/CLAUDE.md` first: it is a nested memory file and does not load on its own.

- **Missing tests** — New code paths and edge cases without an example. The floors are 100% line and
  branch, but `.simplecov` applies them only to a whole-suite `bin/rspec`, so run the suite whole,
  in the probe copy, before claiming coverage holds. Coverage counts every file under `lib/`, so a
  new file nothing requires fails the run with every example green. The probe copy holds no
  untracked file, so when the change set lists one, a run there settles nothing about coverage: hand
  back a whole `bin/rspec` instead.
- **Tests to update or remove** — Changed behavior, obsolete or redundant examples
- **Test quality** — Brittle examples, stubbed subjects, unverified doubles
- **Spec conventions** — A scenario spec asserts the flagged line numbers
  (`contain_exactly(5, 34, 37)`), since a bare count passes when the scanner flags the wrong lines.
  A new rule needs a numbered scenario spec and its matching fixture, with a safe lookalike beside
  the offender. `describe` order mirrors the source file's method order.
- **Vacuous assertions** — Prove that new and changed examples can fail, as below

When the change set holds no Ruby, check what the changed files claim about the suite against
`.simplecov`, `CLAUDE.md` and `spec/CLAUDE.md`, and otherwise return a clean outcome line.

### Probing for Vacuous Assertions

An example that stays green when the line it claims to pin is broken protects nothing. Work only in
the probe copy the prompt names: a separate worktree at the revision under review, which the
orchestrator deletes afterwards. Never probe in the user's checkout. With no copy named, skip the
probe and say so.

Each Bash call can start in the user's checkout, whatever an earlier one changed to. Name the probe
copy in every command, and edit files only by their full path inside it.

Probe new guards first, then bug fixes, then the rest. Past about twenty, stop and list what you did
not reach. An untracked file is not in the copy, so list its examples as unprobed too. For each:

1. Run the example alone and confirm it is green:
   `cd '<probe copy>' && bin/rspec <spec file>:<line>`, where the line is the one its `it` block
   opens on. The summary must say one example ran. Examples built in a loop share that line, so
   select one by the id that `--dry-run --format json` prints, without its leading `./`:
   `bin/rspec 'spec/<name>_spec.rb[1:2:1:1]'`.
1. Break the one production line it pins: negate a condition, change an operator or alter a value.
   `git -C '<probe copy>' diff` must show only that line. When the line holds several values, such
   as character ranges or options, break each in turn.
1. Run it again. It counts as **red** when the example's own expectation fails, or when production
   code raises from the path the line existed to prevent, even if a `before` or `let` made the call,
   as `before { analyzer.scan }` does in the scenario specs. A `SyntaxError`, a `LoadError` or a
   failure in the setup's own code proves nothing: undo it and try a smaller change. It counts as
   green only when a progress dot is printed. `0 failures` with no dot means a `SystemExit` escaped
   and ended the run, which is red when the broken line caused the exit.
1. Undo the change with `git -C '<probe copy>' restore -- <file>`. Never run `git restore` without
   `-C`: in the user's checkout it would discard uncommitted work.

An example that stays green is a finding, naming the production line and the change it survived.
When the line has several examples, check that the others do not already pin it. Close the report
with how many examples you probed, how many went red and which you did not reach.
