# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog] and this project adheres to [Semantic Versioning].

Versions 0.11.0 and earlier were released as [`fasterer`](https://github.com/DamirSvrtan/fasterer),
prior to the fork. From 0.12.0 onward, this is `fastererer`, maintained by ExtractableMedia.

## [Unreleased]

## [2.2.0] - 2026-12-22

### Changed

- [#95]: Annotations from `-f github` now carry the speedup's display name as their title and end
  with the documentation URL, so a reviewer can get from the pull request to the reason an idiom is
  slower. Each line is now
  `::warning file=<path>,line=<line>,title=<display name>::<rule key>: <message>. <url>`. A script
  that matches the whole line needs updating, though the path, line and rule key have not moved.

### Fixed

- [#154]: `fastererer init --version` now prints the version and exits 0. It used to print "version
  unknown" and exit 1, the status that means offenses were found.
- [#154]: Color is now decided separately for stdout and stderr. Redirecting only stderr, as in
  `fastererer 2> errors.log`, used to put color codes in the file, and redirecting only stdout used
  to remove the color from errors in the terminal.

## [2.1.0] - 2026-12-22

### Added

- [#44]: An experimental MCP server, started with `fastererer --mcp`, that lets a coding assistant
  inspect a file or directory and list the available speedups with structured results. It needs the
  `mcp` gem, version 1.x, which you add to your own `Gemfile`.
- [#56]: A `github` value for `-f`/`--format`, emitting [GitHub Actions workflow commands] — one
  `::warning file=<path>,line=<line>::<rule key>: <message>` per offense. The Actions runner renders
  these as inline annotations on the pull request with no external tooling, making it a
  zero-dependency alternative to the reviewdog integration. GitHub caps Actions annotations at 10
  warnings per step, so the README recommends reviewdog for codebases with more findings than that.

### Fixed

- [#44]: A named pipe or device found while scanning a directory is now listed as a file that could
  not be processed. A run used to wait on it, possibly forever.
- [#148]: A file named with a `./` or a doubled slash in its path, as in `fastererer ./user.rb`, is
  now reported without it, the same path a directory scan gives it.

## [2.0.0] - 2026-12-22

### Added

- [#35]: Fastererer now ships its own defaults, so it does useful work with no configuration at all:
  every speedup is enabled and `tmp/**/*.rb`, `vendor/**/*.rb` and `node_modules/**/*.rb` are
  skipped. `.fastererer.yml` now holds only your overrides — you no longer restate the whole list of
  speedups in order to change one of them.
- [#35]: A `fastererer init` subcommand that writes a starter `.fastererer.yml`. Every setting in it
  is commented out except `new_speedups: enable`, so until you edit the file its only effect is that
  new speedups are active as soon as you upgrade. It refuses to overwrite an existing file, exiting
  `2`, unless `--force` is passed. `fastererer init` used to scan a path named `init`; write
  `./init` to scan one now.
- [#35]: A `--show-config` flag that prints every speedup with its state and whether that state came
  from the shipped defaults or your own file, followed by the exclude paths the same way, so you can
  answer "is this on, and why?" without merging two files by eye.
- [#35]: A `new_speedups` setting, one of `enable`, `warn` or `disable`, governing speedups added in
  future releases. A newly added speedup is held back by default: it is named on stderr and reports
  no offenses, so the release that adds it cannot turn a green build red. The next minor release
  turns it on. `pending` is accepted as a synonym for `warn`.
- [#90]: A notice on stderr when excludes cover every Ruby file found, so that a run such as
  `fastererer vendor` no longer looks like a clean scan. The report and the exit status are
  unchanged.

### Changed

- [#35]: `.fastererer.yml` now layers over the shipped defaults instead of standing alone. Keys you
  do not set keep their default value, so an existing config of known speedups set to `true` or
  `false` keeps working unchanged; a speedup set to `false` still disables it, and a key present
  with no value now inherits the default rather than being treated as enabled.
- [#35]: Settings whose names are written as symbols, such as `:exclude_paths:`, used to be ignored
  and now take effect.
- [#35]: A speedup set to anything other than `true`, `false`, `pending` or no value is now reported
  as an error. A value such as `disable` or a quoted `'false'` used to leave the speedup on without
  a word.
- [#35]: A speedup or setting name that fastererer does not know, such as `gsub_vs_trr` or
  `speedup`, is now reported as an error. A misspelled name used to be ignored, so the speedup
  stayed on. Remove any name that no longer exists, such as `parallel_assignment`.
- [#35]: `exclude_paths` in a project config is *added to* the shipped defaults rather than
  replacing them, so adding one exclude does not silently start scanning `vendor/`. This differs
  from RuboCop's `AllCops/Exclude`, which replaces the shipped list.
- [#35]: A `.fastererer.yml` setting that holds the wrong type, such as a list under `speedups` or a
  mapping as an `exclude_paths` entry, is now reported in one line before anything is scanned, in
  the same way as a file that cannot be loaded (see [#128])
- [#90]: A `.fastererer.yml` that is not a regular file, or an `exclude_paths` entry with more than
  1000 brace combinations, is now reported in the same way. A symlink to a regular file still works.
- [#124]: A run now searches the directory tree once instead of twice, and the reported file count
  always matches the files scanned. `FileTraverser#scannable_files` keeps its first result, so
  create a new `FileTraverser` to pick up files added later.

### Fixed

- [#35]: A file named directly on the command line is now scanned even when `exclude_paths` matches
  it. `fastererer vendor/foo.rb` previously reported `0 files inspected, 0 offenses detected` and
  exited `0`, so an excluded path was indistinguishable from a clean scan.
- [#94]: File names, parse errors and configuration errors holding a CI log marker (`##[`, `##vso[`,
  `##teamcity[` or a leading `::`) are now escaped in text output and diagnostics, because CI
  runners give such text a meaning of its own. `--format json` and `--format rdjsonl` write the
  first `#` of a marker as a `\u` escape, which parses to the same value.
- [#123]: A call that breaks two rules now reports both. `array.reverse.each { |item| item.save }`
  reported only `block_vs_symbol_to_proc`, which hid `reverse_each_vs_reverse_each`, and turning
  `block_vs_symbol_to_proc` off in `.fastererer.yml` left the call reporting nothing. Any other rule
  broken by the same call, such as `keys_each_vs_each_key` or `sort_vs_sort_by`, was lost in the
  same way. Runs may report more offenses than before. Code that passed can now fail only where
  `block_vs_symbol_to_proc` is turned off.
- [#123]: `--format json` now lists offenses on the same line in rule key order. Their order could
  change between runs when unrelated lines changed.
- [#125]: `block_vs_symbol_to_proc` no longer flags blocks on `Hash.new` or on core methods that
  always yield two values, such as `each_with_index`, `inject`, `max`, `min` and `sort`. Following
  the advice there usually raised `ArgumentError`, because `&:name` passes the second value to the
  method as an argument.
- [#127]: `block_vs_symbol_to_proc` no longer flags a block with a trailing comma, splat or keyword
  parameter, such as `{ |first,| first.to_s }`, or with a required parameter after an optional one.
  Following the advice there could silently change the result, because `&:to_s` always acts on the
  whole value.
- [#128]: A `.fastererer.yml` that cannot be loaded now prints one line to stderr naming the file
  and the problem, and exits `2` instead of `1`. It used to end in a Ruby backtrace. This covers
  invalid YAML, unsupported tags and aliases, a file that cannot be read and a top level that is not
  a mapping. Nothing is written to stdout in any output format.
- [#131]: File names holding C1 control characters or bidirectional controls are now escaped in text
  output and diagnostics, as other control characters already were. Such a name could display as a
  different one or send control codes to the terminal. `--format json` and `--format rdjsonl` now
  write every non-ASCII character as a `\u` escape, which parses to the same value.
- [#131]: A run no longer stops with a backtrace when a file name, a path argument or the working
  directory is not valid UTF-8, when a file with a non-ASCII name has a syntax error and is not in
  UTF-8, or when non-ASCII names are scanned in an ASCII locale such as `LC_ALL=C`. `exclude_paths`
  also applies to such names in that locale. Output is always UTF-8, even when Ruby runs with an
  internal encoding set, as `-U` does.
- [#133]: An unknown option is now printed with its control characters escaped, as file names
  already are. Unicode line and paragraph separators are escaped as well, there and in file names.

## [1.1.0] - 2026-09-04

### Added

- [#40]: A `-f`/`--format` flag with machine-readable output formats alongside the default `text`:
  `json` (one document with a run `summary` and a flat `offenses` array) and `rdjsonl` (the
  reviewdog Diagnostic Format, one record per offense, ready to pipe into reviewdog for inline PR
  comments). Machine formats write only their payload to stdout and route diagnostics to stderr.

### Changed

- [#77]: Parse errors and the "No such file or directory" message now go to STDERR instead of
  STDOUT. STDOUT carries only offense lines and the statistics line, so it can be piped, grepped or
  redirected on its own.
- [#84]: A path that does not exist now exits with status `2` instead of `0`. Status `1` still
  means "offenses were found", so a CI job or wrapper script can tell a mistyped path from a real
  finding. The exit codes are documented in the README.

### Fixed

- [#77]: The "N offenses detected" statistics line no longer counts offenses suppressed by
  `speedups: <rule>: false` in `.fastererer.yml`. The total previously included suppressed
  offenses, so it could exceed the number of offense lines printed; the two now agree.
- [#84]: An unknown flag now prints its message and exits `2` instead of dumping a Ruby backtrace
  and exiting `1`. Exiting `1` made a mistyped flag indistinguishable from a real finding.
- [#84]: A directory whose name contains glob metacharacters (`pkg[1]`, `a{b}`) is now scanned.
  The name was interpolated into the glob pattern, so such a directory silently reported
  `0 files inspected` and exited `0`. Passing an absolute directory path no longer raises
  `ArgumentError` either.
- [#84]: A missing path no longer reports a clean scan. `fastererer no_such_path` printed
  `1 file inspected, 0 offenses detected` and exited `0`, so a renamed or mistyped directory in CI
  stopped linting while the build stayed green. The statistics line now reads
  `0 files inspected, 0 offenses detected` and the run fails.

## [1.0.0] - 2026-06-05

First stable release of `fastererer` after the fork.

### Changed

- [#9]: Migrate from `ruby_parser` to Ruby's native Prism parser. Prism ships with Ruby itself,
  so this drops the `ruby_parser`, `sexp_processor`, and `racc` dependencies and keeps the
  analyzer in step with current and future Ruby syntax, including Ruby 4.0.

### Added

- [#9]: Detect speedups reached through a safe-navigation chain (e.g. `arr&.first`,
  `arr&.select { … }.first`), which the previous S-expression scanner skipped.
- [#9]: Detect speedups inside `rescue` bodies — getter-vs-`attr_reader`,
  setter-vs-`attr_writer`, and proc-call-vs-`yield` offenses are now scanned in rescue clauses.
- [#15]: Offense output now mirrors RuboCop's format with a `Performance/RuleName` rule name and a
  [fast-ruby](https://github.com/fastruby/fast-ruby) documentation link, e.g.
  `path:line: W: Performance/ForLoopVsEach: For loop is slower than using each. (url)`.

### Fixed

- [#9]: Block calls inside a nested scope (a singleton class or a nested method definition) are
  no longer misattributed to the enclosing method.
- [#9]: Unparseable source now raises a clear error instead of silently reporting no offenses.
- [#28]: `hash_merge_bang_vs_hash_brackets` now flags `Hash#update`, an alias of `Hash#merge!`, but
  only when the receiver is provably a Hash (a `{}` literal, `Hash.new`, or `Hash[...]`). Because
  `update` is also defined on `ActiveRecord`, `ActionController::Parameters`, and others, a bare
  `obj.update(k => v)` is left untouched to avoid false positives.

## [0.12.0] - 2026-05-18

### Added

- [#2]: Explicit support for Ruby 4.0.
- [#42]: `NO_COLOR` env var and `--no-color` flag to suppress ANSI color output. Color also
  auto-disables when STDOUT isn't a TTY (piped output, CI logs, editor integrations).
- [#42]: `--help`/`-h` and `--version`/`-v` CLI flags.

### Changed

- [#1]: Rename the gem from `fasterer` to `fastererer`:
  - Config filename: `.fasterer.yml` → `.fastererer.yml`.
  - Executable: `fasterer` → `fastererer`.
  - Top-level module: `Fasterer` → `Fastererer`.

### Removed

- [#2]: Support for EOL Ruby versions (2.x, 3.0, 3.1, 3.2). Minimum required Ruby is now 3.3.

### Fixed

- `select_last_vs_reverse_detect` no longer reports a false positive when `.last` is called with
  arguments. `.last(n)` can return multiple elements, so `detect` (which only returns the first
  match) isn't an equivalent replacement. Mirrors the same fix for `select_first_vs_detect`
  shipped in 0.10.1.

## 0.11.0

- There have been multiple issues filed with the colorize gem, such as licencing, gem versions etc.
  Due to the easy implementation, fasterer will now leverage an internal implementation of this so
  we don't need to get issues tracked bc of colorize. There might be other issues that arise
  (perhaps somebody leveraging Windows might have issues), but that's okay, we'll solve it.

- There has been a [bug report #102](https://github.com/DamirSvrtan/fasterer/issues/102) that the
  Redis `#keys` method shouldn't trigger `Hash#each_key` recommendation. It's not possible to detect
  that what is the receiver of the keys method call, but the keys method called on the Hash doesn't
  accept arguments while the redis one does. So not an ideal solution, but should fix any issues for
  now.


## 0.10.1

- There has been a [bug report #99](https://github.com/DamirSvrtan/fasterer/issues/99) that the
  `select_first_vs_detect` reports false positives when first gets an argument passed in. If there
  is an argument passed in, the detect method is not suitable, since it always returns the first
  element matching (can't return multiple items).

## 0.10.0

- Due to issues while setting up builds with Github Actions, I have dropped Ruby 2.2
  support. It's EOL date was 2018-03-31, and I don't have the bandwidth to support
  deprecated Ruby versions. The only reason at this point why Ruby versions 2.3, 2.4
  and 2.5 are supported is because they still work with other dependencies, so it's
  no effort currently to support them. Once they become issues, they'll probably be
  dropped.
- Upgrade to ruby_parser 3.19.1 that fully supports Ruby 3.1

## 0.9.0

- Ruby 3 support! Merged in [#85](https://github.com/DamirSvrtan/fasterer/pull/85), a PR that
  relaxed Ruby version constraints and added a minor change to support Ruby 3.0. Thanks to
  [swiknaba](https://github.com/swiknaba).

## 0.8.3

- Merged in [#79](https://github.com/DamirSvrtan/fasterer/pull/79), a PR that makes sure the output
  is green when there are no failures.

## 0.8.2

- Fixes [#77](https://github.com/DamirSvrtan/fasterer/issues/77). An error occurs on the symbol to
  proc check when somebody invokes a method with no arguments on an array or range inside of the
  inspected block. Seems like a bug in the inspected code, but nevertheless it is a code path we
  need to support.

## 0.8.1

- Ignore lambda literals when checking symbol to proc. Thanks to [kiyot](https://github.com/kiyot)
  for his fix in PR [#74](https://github.com/DamirSvrtan/fasterer/pull/74).

## 0.8.0

- Dropped support for ruby versions below 2.2.0 and locks ruby_parser to be above or equal to
  1.14.1. The new ruby_parser version 1.14.1 explicitly
  [requires ruby versions above 2.2.0](https://github.com/seattlerb/ruby_parser/issues/298#issuecomment-539795933),
  so this affects fasterer as well.

## 0.7.1

- Fix `check_symbol_to_proc` rule from crashing when there is no receiver [#67](https://github.com/DamirSvrtan/fasterer/pull/67)

## 0.7.0

- More inclusive `check_symbol_to_proc` rule - don't only look at #each but any method that could
  leverage the symbol to proc rule. Merged through
  [#41](https://github.com/DamirSvrtan/fasterer/pull/41)

## 0.6.0

- Enable placing the `.fasterer.yml` file not just in the current dir, but in any parent directory
  as well.

## 0.5.1

- Upgrade to ruby_parser 3.13.0 that fully supports Ruby 2.6

## 0.5.0

- New style of outputting offenses:
  `spec/support/output/sample_code.rb:1 For loop is slower than using each.`

## 0.4.1
- Upgrade ruby parser version to 3.11.0 (to stop warnings)

## 0.4.0
- Better error message on each_key
- Update Ruby Parser to ~> 3.9
- Support Ruby 2.3

[GitHub Actions workflow commands]: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands
[Keep a Changelog]: https://keepachangelog.com
[Semantic Versioning]: https://semver.org/spec/v2.0.0.html
[Unreleased]: https://github.com/ExtractableMedia/fastererer/compare/v2.2.0...HEAD
[2.2.0]: https://github.com/ExtractableMedia/fastererer/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/ExtractableMedia/fastererer/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/ExtractableMedia/fastererer/compare/v1.1.0...v2.0.0
[1.1.0]: https://github.com/ExtractableMedia/fastererer/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/ExtractableMedia/fastererer/compare/v0.12.0...v1.0.0
[0.12.0]: https://github.com/ExtractableMedia/fastererer/compare/v0.11.0...v0.12.0
[#1]: https://github.com/ExtractableMedia/fastererer/pull/1
[#2]: https://github.com/ExtractableMedia/fastererer/pull/2
[#9]: https://github.com/ExtractableMedia/fastererer/pull/9
[#15]: https://github.com/ExtractableMedia/fastererer/pull/15
[#28]: https://github.com/ExtractableMedia/fastererer/issues/28
[#35]: https://github.com/ExtractableMedia/fastererer/issues/35
[#40]: https://github.com/ExtractableMedia/fastererer/issues/40
[#42]: https://github.com/ExtractableMedia/fastererer/pull/42
[#44]: https://github.com/ExtractableMedia/fastererer/issues/44
[#56]: https://github.com/ExtractableMedia/fastererer/issues/56
[#77]: https://github.com/ExtractableMedia/fastererer/issues/77
[#84]: https://github.com/ExtractableMedia/fastererer/pull/84
[#90]: https://github.com/ExtractableMedia/fastererer/pull/90
[#94]: https://github.com/ExtractableMedia/fastererer/issues/94
[#95]: https://github.com/ExtractableMedia/fastererer/issues/95
[#123]: https://github.com/ExtractableMedia/fastererer/issues/123
[#124]: https://github.com/ExtractableMedia/fastererer/issues/124
[#125]: https://github.com/ExtractableMedia/fastererer/issues/125
[#127]: https://github.com/ExtractableMedia/fastererer/pull/127
[#128]: https://github.com/ExtractableMedia/fastererer/issues/128
[#131]: https://github.com/ExtractableMedia/fastererer/pull/131
[#133]: https://github.com/ExtractableMedia/fastererer/pull/133
[#148]: https://github.com/ExtractableMedia/fastererer/pull/148
[#154]: https://github.com/ExtractableMedia/fastererer/pull/154
