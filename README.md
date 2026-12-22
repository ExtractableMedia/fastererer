# Fastererer

[![CI](https://github.com/ExtractableMedia/fastererer/actions/workflows/ci.yml/badge.svg)](https://github.com/ExtractableMedia/fastererer/actions/workflows/ci.yml)
[![Gem Version](https://badge.fury.io/rb/fastererer.svg)](https://badge.fury.io/rb/fastererer)
[![Gem Downloads](https://img.shields.io/gem/dt/fastererer.svg)](https://rubygems.org/gems/fastererer)

[Roadmap][roadmap-project] |
[Changelog](./CHANGELOG.md) |
[Contributing](./CONTRIBUTING.md)

`fastererer` is a static analyzer that suggests speed improvements for Ruby code, inspired by
[fast-ruby][fast-ruby] and [Sferik's talk at Baruco Conf][sferik-talk]. It's a maintained fork of
[fasterer][fasterer] with Ruby 3.3+ support and native [Prism][prism] parsing.

Suggestions aren't gospel — many trade clarity for marginal speed gains. Use judgment,
especially in non-performance-critical Rails code; the wins matter most in hot paths like web
frameworks and request middleware.

## Installation

Add to your `Gemfile`:

```ruby
group :development do
  gem 'fastererer', require: false
end
```

Then run `bundle install`. Or install directly:

```shell
gem install fastererer
```

Fastererer requires Ruby 3.3 or higher.

## Usage

Run from the root of your project to scan everything:

```shell
bundle exec fastererer
```

Pass a path to scan a specific file or directory:

```shell
bundle exec fastererer app/models
bundle exec fastererer app/models/post.rb
```

Write a starter configuration file, or ask what configuration is in effect:

```shell
bundle exec fastererer init
bundle exec fastererer --show-config
```

Fastererer exits with status `1` when offenses are found and `2` when it cannot scan, such as when
the path it was given does not exist, making it suitable for CI. See [Exit codes](#exit-codes).

## Example output

Each offense is reported on a single line, following the same shape as
RuboCop and its plugins (`path:line: SEVERITY: Department/RuleName: message.
(url)`), so the rule name and a link to documentation are always visible:

```text
app/models/post.rb:57: W: Performance/SelectFirstVsDetect: Array#select.first is slower than Array#detect. (https://github.com/fastruby/fast-ruby#enumerabledetect-vs-enumerableselectfirst-code)
app/models/post.rb:61: W: Performance/SelectFirstVsDetect: Array#select.first is slower than Array#detect. (https://github.com/fastruby/fast-ruby#enumerabledetect-vs-enumerableselectfirst-code)

db/seeds/cities.rb:15: W: Performance/KeysEachVsEachKey: Hash#keys.each is slower than Hash#each_key. N.B. Hash#each_key cannot be used if the hash is modified during the each block. (https://github.com/fastruby/fast-ruby#hasheach_key-instead-of-hashkeyseach-code)

test/options_test.rb:84: W: Performance/HashMergeBangVsHashBrackets: Hash#merge! with one argument is slower than Hash#[]. (https://github.com/fastruby/fast-ruby#hashmerge-vs-hash-code)

test/module_test.rb:272: W: Performance/RescueVsRespondTo: Don't rescue NoMethodError, rather check with respond_to?. (https://github.com/fastruby/fast-ruby#beginrescue-vs-respond_to-for-control-flow-code)

spec/cache/mem_cache_store_spec.rb:161: W: Performance/GsubVsTr: Using tr is faster than gsub when replacing a single character in a string with another single character. (https://github.com/fastruby/fast-ruby#stringgsub-vs-stringtr-code)
```

The rule name (e.g. `Performance/SelectFirstVsDetect`) is derived from the
underlying snake_case rule key (e.g. `select_first_vs_detect`), which is what
you reference in `.fastererer.yml` under `speedups:` to disable a rule.
Descriptions and documentation URLs live in `config/locales/en.yml`.

## Output formats

By default fastererer prints the human-readable text shown above. Pass `-f`/`--format` to emit
machine-readable output for editors, log aggregators, or CI reporters instead:

```shell
fastererer -f json      # single JSON document, includes a run summary
fastererer -f rdjsonl   # reviewdog JSON Lines, one record per offense
fastererer -f github    # GitHub Actions workflow commands, one per offense
fastererer -f text      # the default
```

Machine formats write only their payload to stdout; diagnostics (parse errors, a missing path) go to
stderr, so `fastererer -f json > findings.json` captures clean JSON. An unrecognized format name is
a usage error: the name is reported on stderr and fastererer exits `2` without scanning.

Color is decided separately for stdout and stderr, and is off for whichever isn't a terminal. It is
also off when `NO_COLOR` is set (see [no-color.org](https://no-color.org/)) or `--no-color` is
passed. So CI logs, piped output (`fastererer | grep`) and editor integrations get plain text
without configuration.

`-f json` produces one document with a `summary` of run counts and a flat `offenses` array (each
offense carries `path`, `line`, `rule`, `rule_key`, `message`, and `url`). `rule` is the display
name; `rule_key` is the identifier to write under `speedups:` in `.fastererer.yml`, so a consumer
can offer to silence a rule without guessing at the name:

```json
{
  "metadata": { "fastererer_version": "1.0.0" },
  "summary": { "offense_count": 1, "inspected_file_count": 12, "unparsable_file_count": 0 },
  "offenses": [
    {
      "path": "app/models/post.rb",
      "line": 57,
      "rule": "Performance/SelectFirstVsDetect",
      "rule_key": "select_first_vs_detect",
      "message": "Array#select.first is slower than Array#detect",
      "url": "https://github.com/fastruby/fast-ruby#enumerabledetect-vs-enumerableselectfirst-code"
    }
  ]
}
```

`-f rdjsonl` follows the [reviewdog Diagnostic Format][rdf], one JSON object per line, ready to pipe
straight into reviewdog (see [CI integration](#ci-integration)). `code.value` carries the rule key
rather than the display name, because reviewdog renders it into the pull request comment and the key
is the name a reader can act on — the one to add under `speedups:` in `.fastererer.yml`:

```json
{"message":"Array#select.first is slower than Array#detect","location":{"path":"app/models/post.rb","range":{"start":{"line":57}}},"severity":"WARNING","code":{"value":"select_first_vs_detect","url":"https://github.com/fastruby/fast-ruby#enumerabledetect-vs-enumerableselectfirst-code"}}
```

`-f github` emits [GitHub Actions workflow commands][workflow-commands], one `::warning` line per
offense, which the Actions runner turns into inline annotations on the pull request without any
other tooling (see [Inline annotations on GitHub Actions](#inline-annotations-on-github-actions)).
The display name becomes the annotation's title. The message leads with the rule key, for the same
reason `rdjsonl` puts it in `code.value`, and ends with the documentation URL:

```text
::warning file=app/models/post.rb,line=57,title=Performance/SelectFirstVsDetect::select_first_vs_detect: Array#select.first is slower than Array#detect. https://github.com/fastruby/fast-ruby#enumerabledetect-vs-enumerableselectfirst-code
```

Paths, titles and messages are percent-encoded where the workflow command syntax requires it, so a
file name containing a comma or colon still lands on the right line.

## MCP server (experimental)

Fastererer can run as a [Model Context Protocol][mcp] server, so a coding assistant such as Claude
Code, Cursor or VS Code can check code and get structured results back. The tools and their output
may change while this is experimental.

The server needs the `mcp` gem, which fastererer does not install for you:

```ruby
group :development do
  gem 'fastererer', require: false
  gem 'mcp', '~> 1.0', require: false
end
```

Then register it from the root of your project. For Claude Code:

```shell
claude mcp add fastererer -- bundle exec fastererer --mcp
```

Many other clients take a JSON entry like this one. The top-level key and the supported fields vary,
so check your client's documentation:

```json
{
  "mcpServers": {
    "fastererer": {
      "type": "stdio",
      "command": "bundle",
      "args": ["exec", "fastererer", "--mcp"],
      "cwd": "/path/to/your/project"
    }
  }
}
```

The client starts the server, so there is no need to run `fastererer --mcp` yourself. One process
serves a whole session, and each new session starts another. Edits to your code and to
`.fastererer.yml` take effect without a restart.

| Tool | What it does |
| ---- | ------------ |
| `fastererer_inspection` | Inspects the file or directory given as `path`. Returns the `summary` and `offenses` of `-f json`, plus an `unparsable_files` list giving the `path` and `error` of each file that could not be scanned. |
| `fastererer_list_checks` | Lists every speedup by its `.fastererer.yml` key, with its `rule` name, whether it is `enabled` in this project, whether it is `held_back` as described under [When a new speedup ships](#when-a-new-speedup-ships), its `description` and its `url`. |

Neither tool changes a file. As on the command line, `exclude_paths` applies to a directory but not
to a file you name. `fastererer_inspection` can inspect any path your user account can read, not
only the project, so keep that in mind before letting an assistant call it without asking.

## Configuration

Fastererer works with no configuration. Out of the box every speedup is active, and `tmp/`,
`vendor/` and `node_modules/` are skipped.

Add a `.fastererer.yml` at the root of your project (or any ancestor directory) only when you want
to change something. The file holds **your overrides**: anything you leave out keeps the value
fastererer ships with, so you never restate the full list.

### Turning a speedup off

List only the speedups you want to change. Every speedup you don't mention stays on.

```yaml
speedups:
  each_with_index_vs_while: false
  gsub_vs_tr: false
```

Set a speedup to `false` to switch it off. `true` is only needed to turn on a speedup that is held
back, as described under [When a new speedup ships](#when-a-new-speedup-ships), and `pending` holds
one back. A key with no value inherits the shipped default rather than being read as off. Any other
value, such as `disable` or a quoted `'false'`, is reported as an error. So is a speedup or setting
name fastererer does not know, so a typo cannot leave a speedup on unnoticed.

The keys are the snake_case names listed under [Available speedups](#available-speedups). Offense
output shows the same rule in its display form: `gsub_vs_tr` reports as `Performance/GsubVsTr`.

### Excluding files and directories

Fastererer already skips `tmp/**/*.rb`, `vendor/**/*.rb` and `node_modules/**/*.rb`. Add your own:

```yaml
exclude_paths:
  - 'db/schema.rb'
```

> **Note:** Paths you list here are **added to** the three defaults above, not substituted for them.
> This differs from RuboCop, where `AllCops/Exclude` replaces the shipped list and adding one entry
> silently drops the rest.

Globs resolve relative to the directory you run from. A file named directly on the command line is
always scanned, even when `exclude_paths` matches it, so `fastererer vendor/foo.rb` inspects that
file rather than reporting a clean scan. Excludes do apply to a directory you name: when they cover
every Ruby file in it, fastererer says on the error stream that nothing was scanned.

An entry can hold alternatives in braces, such as `{db,config}/*.rb`, up to 1000 combinations.

### Seeing your effective configuration

`--show-config` prints every speedup with its state and where that state came from, so you can
answer "is this on, and why?" without merging two files by eye. It is also the authoritative list of
speedup keys. It reports on the directory you run it from, so it takes no path or `--format`.

```text
$ bundle exec fastererer --show-config
Defaults:       /path/to/gems/fastererer-1.2.0/config/default.yml
Project config: /path/to/app/.fastererer.yml
New speedups:   warn (default)

Speedups
  block_vs_symbol_to_proc             enabled      default
  each_with_index_vs_while            disabled     project
  some_new_speedup                    held back    default
  ...

Exclude paths
  tmp/**/*.rb                         default
  vendor/**/*.rb                      default
  node_modules/**/*.rb                default
  db/schema.rb                        project
```

`held back` is deliberately distinct from `disabled`: a speedup that is off because you switched it
off and one that is off because it is new are different situations with different fixes.

### Writing a starter configuration

`fastererer init` writes a `.fastererer.yml` with every setting commented out except
`new_speedups: enable`. Until you edit it, the file changes one thing: new speedups are active as
soon as you upgrade, instead of being held back as described under
[When a new speedup ships](#when-a-new-speedup-ships). It refuses to overwrite an existing file,
exiting `2`, unless you pass `--force`. When the existing file is a symlink, `--force` replaces the
link and leaves the file it points to alone.

Fastererer uses only the nearest `.fastererer.yml`, so running `init` below a directory that already
has one means runs from there no longer use the settings above it. `init` names the file it takes
over from when that happens.

```shell
bundle exec fastererer init
```

If you have a file or directory genuinely named `init`, write `./init` to scan it. `init` must be
the first argument.

### When a new speedup ships

A release may add new speedups. Turning one on for everyone the moment it ships would change what
fails your build without warning, so a newly added speedup starts out **held back**: fastererer
names it on the error stream and reports no offenses for it. The release that adds a speedup
therefore never turns a green build red because of it. The next minor release turns the speedup on,
which gives you until then to fix its offenses or set it to `false`.

`new_speedups` decides what happens to held-back speedups:

| Value | What happens |
| ----- | ------------ |
| `warn` | They are named on the error stream, report no offenses and do not affect the exit status. This is what you get if you don't set it. |
| `enable` | They are active as soon as you upgrade to the release that adds them. |
| `disable` | They stay off, silently, until the release that turns them on. To keep one off for good, set it to `false` under `speedups:`. |

```yaml
new_speedups: enable
```

Setting a speedup to `true` or `false` under `speedups:` always wins over `new_speedups`, so you can
adopt them one at a time. `pending` is accepted as a synonym for `warn`, for anyone with RuboCop's
`NewCops` in muscle memory.

### Available speedups

```text
block_vs_symbol_to_proc            keys_each_vs_each_key
each_with_index_vs_while           map_flatten_vs_flat_map
fetch_with_argument_vs_block       module_eval
for_loop_vs_each                   proc_call_vs_yield
getter_vs_attr_reader              rescue_vs_respond_to
gsub_vs_tr                         reverse_each_vs_reverse_each
hash_merge_bang_vs_hash_brackets   select_first_vs_detect
include_vs_cover_on_range          select_last_vs_reverse_detect
setter_vs_attr_writer              shuffle_first_vs_sample
sort_vs_sort_by
```

## CI integration

Fastererer's non-zero exit status on offenses makes it drop-in for CI. A minimal GitHub Actions
step:

```yaml
- name: Run fastererer
  run: bundle exec fastererer
```

### Exit codes

| Status | Meaning |
| ------ | ------- |
| `0` | The scan completed and no offenses were found, or `init` or `--show-config` succeeded |
| `1` | The scan completed and offenses were found |
| `2` | Usage error — an unknown flag or format, an argument the command does not take, a path that does not exist or a `.fastererer.yml` that cannot be loaded or written, including one that `init` will not overwrite, or `--mcp` without the `mcp` gem. Nothing was scanned. |

Status `2` is kept distinct from `1` so a wrapper script can tell "the tool ran and found problems"
from "you invoked me wrong". A renamed directory, a mistyped flag, an unknown `--format` value or a
broken `.fastererer.yml` fails the build instead of reporting a clean scan.

### Inline PR comments with reviewdog

The `rdjsonl` format is consumed natively by [reviewdog](https://github.com/reviewdog/reviewdog),
which can post findings as inline GitHub PR review comments:

```shell
bundle exec fastererer -f rdjsonl \
  | reviewdog -f=rdjsonl -name=fastererer -filter-mode=nofilter -reporter=github-pr-review
```

`-filter-mode=nofilter` reports every finding, not only those on lines the pull request touched,
which is what reviewdog does by default. Findings outside the diff cannot be posted as inline
review comments — GitHub's review API does not allow it — so reviewdog falls back to check
annotations for those. `-name=fastererer` attributes the comments, since the rdjsonl record carries
no tool name of its own. `-reporter=github-pr-review` needs `pull-requests: write`.

A pipeline returns the status of its last command, so run it with `set -o pipefail` in Bash.
Otherwise a scan that could not run, such as one with a broken `.fastererer.yml`, passes silently.

Run fastererer from the repository root and let the path default to `.`. reviewdog matches findings
against the pull request by repository-relative path. It corrects an absolute path under the current
directory, but one outside it will not match and can expose the runner's directory layout.

### Inline annotations on GitHub Actions

The `github` format needs no external tooling at all — the Actions runner reads the workflow
commands straight off stdout and renders them as inline annotations:

```yaml
- name: Run fastererer
  run: bundle exec fastererer -f github
```

fastererer exits `1` when it finds anything, so this step fails the job. The annotations render
either way. To keep them advisory, accept only that status, so a scan that could not run still
fails:

```yaml
- name: Run fastererer
  run: bundle exec fastererer -f github || [ $? -eq 1 ]
```

The reviewdog pipeline above fails on findings too when it runs with `set -o pipefail`. Without it,
the job takes reviewdog's status.

Every finding is emitted; nothing is filtered to the pull request diff. Findings on lines the pull
request does not touch appear in the check run's annotation list rather than inline in Files
Changed.

Run fastererer from the repository root and let the path default to `.`, since annotations are
anchored by repository-relative path. A step with its own `working-directory` emits paths that match
nothing, and an absolute path outside the workspace reaches the check run unchanged, which can
expose the runner's directory layout.

GitHub caps Actions annotations at [10 warnings per step][annotation-limits], and silently drops the
rest with no indication in the UI. The job log still lists every message, but without its file or
line, so rerun with `-f text` to locate the findings past the cap. Below that ceiling this is the
simplest possible integration. Above it, pipe the `rdjsonl` output to reviewdog with
`-reporter=github-check`, which posts every finding as an annotation through the Checks API, at the
cost of installing reviewdog and granting it `checks: write`.

## Migrating from fasterer

`fastererer` is a hard fork of [fasterer][fasterer] at v0.11.0. To migrate an existing project:

1. Replace `gem 'fasterer'` with `gem 'fastererer'` in your `Gemfile`
2. Rename `.fasterer.yml` to `.fastererer.yml`
3. Update CI commands from `fasterer` to `fastererer`

Your existing file keeps working, as long as each speedup in it is listed under
[Available speedups](#available-speedups) and is set to `true`, `false` or no value. Remove any
other name, such as `parallel_assignment` from an early release of fasterer. Because a project
config now layers over the defaults, you can trim it to just the speedups you set to `false` and the
paths you exclude beyond the defaults.

## Roadmap

Roadmap items are tracked in the [Fastererer Roadmap][roadmap-project] project.

## Questions?

Have a question? Start a [discussion][discussions] — questions, ideas, and show-and-tell are all
welcome there.

## Bugs?

Found a bug? [Open an issue][issues] or send a pull request.

## Development

Clone the repo and run `bin/setup` to install dependencies. Run tests with `bin/rspec`. See
[CONTRIBUTING.md](./CONTRIBUTING.md) for the full development workflow.

## License

Fastererer is released under the [MIT License](./LICENSE.txt).

## Code of Conduct

Everyone interacting in this project's codebases, issue trackers, and discussions is expected to
follow the [Code of Conduct](./CODE_OF_CONDUCT.md).

## Special Thanks

Fastererer carries forward [Damir Svrtan][damir-svrtan]'s [fasterer][fasterer] (v0.11.0 was the
fork point). Thanks to Damir for the original work, and to the [fast-ruby][fast-ruby] community
for the idiom catalog that drives the speed checks.

[annotation-limits]: https://docs.github.com/en/rest/checks/runs
[damir-svrtan]: https://github.com/DamirSvrtan
[discussions]: https://github.com/ExtractableMedia/fastererer/discussions
[fast-ruby]: https://github.com/fastruby/fast-ruby
[fasterer]: https://github.com/DamirSvrtan/fasterer
[issues]: https://github.com/ExtractableMedia/fastererer/issues
[mcp]: https://modelcontextprotocol.io
[prism]: https://github.com/ruby/prism
[rdf]: https://github.com/reviewdog/reviewdog/tree/master/proto/rdf
[roadmap-project]: https://github.com/orgs/ExtractableMedia/projects/1
[sferik-talk]: https://speakerdeck.com/sferik/writing-fast-ruby
[workflow-commands]: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands
