---
name: publish-it
description: >-
  Cut the next fastererer release from main: reconcile the changelog, bump the version, merge the
  release pull request, tag the merged commit, publish the gem to RubyGems through the gated
  workflow and create the GitHub Release. Run it once the work to release has merged.
disable-model-invocation: true
---

# Publish It

Cut the next `fastererer` release: bump the version, promote `[Unreleased]` into a dated section,
merge that through a pull request, tag the merged commit, publish the gem to RubyGems and create the
matching GitHub Release.

This skill publishes. It does not prepare branches for merge — `/ship-it` does that, and it is what
records each change in `[Unreleased]` as the work lands. By the time `/publish-it` runs, the
changelog should already be complete; Step 1 is a safety net for anything that merged without it.

Run it from `main`, with the work you intend to release already merged.

## Overview

1. Reconcile the changelog against pull requests merged since the last tag
1. Determine the new version number, defaulting from the now-complete `[Unreleased]` section
1. Bump `lib/fastererer/version.rb` and `Gemfile.lock`, and promote `[Unreleased]` into a new dated
   section per [Keep a Changelog 1.1.0]
1. Commit, push, open a pull request, wait for CI and merge with "Rebase and merge"
1. Sync local `main` with `origin/main`
1. Tag the merged commit once CI has passed on it, push the tag and watch the gated release workflow
   publish the gem to RubyGems once a human approves the deployment
1. Create the GitHub Release from the new changelog section and confirm the posted body carries the
   expected changelog sections

[Keep a Changelog 1.1.0]: https://keepachangelog.com/en/1.1.0/

## Scratch directory

Several steps write temporary files. Create one run directory up front and reuse it, rather than
scattering fixed names through `/tmp`:

```bash
RUN_DIR=$(mktemp -d '<session scratchpad>/publish-it.XXXXXXXX') || {
  echo 'HALT: could not create a run directory'; exit 1; }
echo "$RUN_DIR"
```

`<session scratchpad>` is the scratchpad directory this session's environment names, which the
`Write` tool can reach without a permission prompt; when it names none, use `${TMPDIR:-/tmp}` in
double quotes. `mktemp -d` creates the directory mode 0700 with an unpredictable suffix, so no
leftover file from an earlier run can be read back and published as this run's release notes.

**Record the printed path and write it literally into every later command.** Do not wrap this in a
`trap … EXIT` cleanup: each Bash call runs in its own shell, so the trap fires at the end of the
very command that created the directory. Remove the directory in Step 7, after the release body has
been verified.

## Process

### Preflight checks

Before starting Step 1, verify the environment is in a known state. Every path below is relative to
the repository root, so run from there:

1. **Confirm the tooling is present and `gh` is authenticated:**

   ```bash
   gh api user --jq .login
   gh api 'repos/{owner}/{repo}' --jq .permissions.push
   command -v curl ruby perl
   ```

   The second line must print `true`: merging pull requests and creating releases need write access.
   These stand in for `gh auth status`, which permission rules often deny because one of its flags
   prints the token. The third must print a path for each tool. A missing one should abort here
   rather than mid-release.

1. **Fetch the latest refs and tags from origin** so subsequent comparisons are accurate:

   ```bash
   git fetch --tags origin
   ```

1. **Confirm the current branch and the working tree:**

   ```bash
   git branch --show-current
   git status --porcelain --untracked-files=no
   ```

   The branch should be `main` with nothing modified. Untracked files are tolerated. Two other
   states are a release an earlier run left unfinished. Show the user what is there and ask whether
   to continue it or stop:

   - **On a `release-v*` branch:** skip the rest of preflight, which reads `main` and would misjudge
     a release under way. `NEW_VERSION` is the version in the branch's name. Continue as "Resume a
     release branch" below says.
   - **On `main`, with nothing modified beyond `lib/fastererer/version.rb`, `Gemfile.lock` and
     `CHANGELOG.md`:** `git diff` shows how far the earlier run got:

     | Modified | Continue at |
     | --- | --- |
     | `CHANGELOG.md` alone | The next preflight check, then Step 1, keeping the edits |
     | All three, with a dated section for the version now in `version.rb` | The end of Step 3, where the diff is confirmed |
     | `version.rb`, without that section or without `Gemfile.lock` | Step 3's first unfinished sub-step |

     For the last two, skip the rest of preflight. `NEW_VERSION` is the version now in
     `version.rb`: confirm it with the user and run Step 2's tag check, since nothing records that
     either was done.

   Anything else: abort and surface it. Do not auto-switch, stash or discard, since the user may
   have intentional work in progress.

1. **Bring `main` level with origin** before anything reads the changelog or the version:

   ```bash
   git pull --ff-only origin main &&
     [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] ||
     { echo 'HALT: main is not level with origin/main'; exit 1; }
   ```

   A local `main` that is ahead also stops here, since its unpushed commits would go into the
   release pull request. Do not reset it: surface the difference.

1. **Look for an unfinished release.** `main` may carry a version that never got all the way out:

   ```bash
   VERSION=$(ruby -e "require_relative 'lib/fastererer/version'; puts Fastererer::VERSION")
   git ls-remote --exit-code origin "refs/tags/v${VERSION:?}" >/dev/null; rc=$?
   case $rc in
     0) echo "v$VERSION tag: present" ;;
     2) echo "v$VERSION tag: missing"; git tag --list "v$VERSION" ;;
     *) echo "HALT: ls-remote failed ($rc)"; exit 1 ;;
   esac
   API=https://rubygems.org/api/v2/rubygems/fastererer/versions
   code=$(curl -sS -o /dev/null -w '%{http_code}' "$API/$VERSION.json") || exit 1
   case $code in
     200) echo "gem $VERSION: present" ;;
     404) echo "gem $VERSION: missing" ;;
     *) echo "HALT: RubyGems answered $code"; exit 1 ;;
   esac
   if gh api "repos/{owner}/{repo}/releases/tags/v$VERSION" --jq .html_url 2>"$RUN_DIR/release.err"
   then echo "GitHub Release v$VERSION: present"
   elif grep -q 'HTTP 404' "$RUN_DIR/release.err"; then echo "GitHub Release v$VERSION: missing"
   else cat "$RUN_DIR/release.err"; echo 'HALT: cannot read the release'; exit 1
   fi
   gh pr list --base main --state open --json number,headRefName,title \
     --jq '.[] | select(.headRefName | startswith("release-v"))'
   ```

   Go to the first one missing, telling the user which release is being finished. `NEW_VERSION` is
   then `VERSION`, and `PR` is the number
   `gh pr list --state merged --head "release-v$VERSION" --json number` gives. Once the tag exists,
   `SHA` is the commit it names, from `git rev-list -n 1 "v$VERSION"`:

   | First thing missing | Continue at |
   | --- | --- |
   | Tag | Step 6, from the start |
   | Gem | Step 6, "Find the release run", unless that run already succeeded |
   | GitHub Release | Step 7 |
   | Nothing | "Resume a release branch" below for an open `release-v*` pull request, otherwise Step 1 |

   - **A tag name printed under "tag: missing"** is a local leftover from a push that failed.
     Confirm with the user, then delete it with `git tag -d` before Step 6, which would otherwise
     read it as the last release and then fail to create it.
   - **When only the gem is missing, read the release run's conclusion first:**

     ```bash
     gh run list --workflow release.yml --commit "${SHA:?}" --json conclusion,url
     ```

     After a `success` the gem was published, and RubyGems answers 404 for a yanked version as it
     does for a missing one. Ask the user whether it was yanked. If so, that release is finished:
     go on as if nothing were missing.

#### Resume a release branch

`<branch>` is the `release-v*` branch, checked out or found through its open pull request, and
`NEW_VERSION` is the version in its name, not the one `main` carries:

```bash
git status --porcelain --untracked-files=no
gh pr list --base main --head '<branch>' --state all --json number,state,headRefOid
git log --oneline 'origin/main..<branch>'
```

Use the first row that applies, or the last one when a pull request was closed unmerged, with `PR`
and the release commit's SHA from the pull request's `number` and `headRefOid`:

| State | Continue at |
| --- | --- |
| Pull request merged | Step 5 |
| Pull request open | Step 4, "Wait for CI" |
| Release commit on the branch, no pull request | Step 4, "Build the release notes" |
| No commit on the branch, release edits uncommitted | Step 4, "Commit using `/commit`" |
| Anything else, such as a closed pull request | Nowhere: stop and ask the user |

The last command fails when the branch exists only on origin, which is fine for an open pull
request. Stop and show the difference when a branch with a commit also has uncommitted edits, or
when its local tip is not the open pull request's `headRefOid`.

### Step 1: Reconcile the changelog against merged pull requests

`/ship-it` should already have recorded each merged change, so this step normally finds nothing to
add. It runs first regardless, because Step 2's suggested bump reads `[Unreleased]` and is only
trustworthy against a complete section.

1. **List pull requests merged into `main` since the last version tag:**

   ```bash
   LAST_TAG=$(git describe --tags --abbrev=0) || exit 1
   LAST_TAG_DATE=$(git log -1 --format=%aI "$LAST_TAG" | cut -c1-10)
   merged=$(gh pr list --base main --state merged --search "merged:>=$LAST_TAG_DATE" --limit 100 \
     --json number,title,mergeCommit,closingIssuesReferences --jq '.[]
       | ([.closingIssuesReferences[].number] | tostring) as $closes
       | "\(.mergeCommit.oid) #\(.number) closes=\($closes) \(.title)"') ||
     { echo 'HALT: could not list the pull requests'; exit 1; }
   printf '%s\n' "$merged" | while read -r oid rest; do
     [ -z "$oid" ] || git merge-base --is-ancestor "$oid" "$LAST_TAG" || printf '%s\n' "$rest"
   done
   ```

   The `cut` truncates the tag's commit timestamp to `YYYY-MM-DD`, which is the format GitHub's
   search API matches reliably. That window takes in the whole day of the last release, so the loop
   drops every pull request the tag already contains.

1. **Add an entry for each user-facing change that isn't represented.** An entry's `[#N]` label may
   carry the pull request's number or that of an issue it closes, so match on either. Leave out the
   rest that warrant no entry by the test in Step 8, Record the change in the changelog, of
   `.claude/skills/ship-it/SKILL.md`. Then ask one question with `AskUserQuestion` that lists the
   user-facing gaps, with a Keep a Changelog section for each, and names the pull requests judged
   internal so that the user can overrule it.

   Write each entry exactly as that same step describes — the leading `[#N]:` label, the matching
   link definition in the block at the bottom, ascending by number. Read the step; do not run the
   skill. It is the primary path and this one is the exception, so keep the format defined in one
   place rather than restating it here and letting the two drift.

1. **If nothing needed adding, continue to Step 2.** That is the expected outcome when `/ship-it`
   has been run on each branch, and it is not a reason to stop — the release itself is still ahead.
   Say which of the two reasons applies: every merged pull request already has an entry, or nothing
   that merged warranted one. A window of only tooling, CI, dependency and documentation work
   reaches this point with `[Unreleased]` still empty, and reporting that as "already recorded"
   would be false. An empty `[Unreleased]` aborts in Step 2.

### Step 2: Determine the new version

1. **Read the current version** from `lib/fastererer/version.rb`:

   ```bash
   ruby -e "require_relative 'lib/fastererer/version'; puts Fastererer::VERSION"
   ```

1. **Inspect the reconciled `[Unreleased]` section** of `CHANGELOG.md` to suggest the appropriate
   bump. The gem is past 1.0.0 and the changelog claims Semantic Versioning, so a breaking change is
   a major bump rather than a minor one:

   - `### Removed` entries, or a `### Changed` entry describing a breaking change → suggest a
     **major** bump (e.g. `1.0.0 → 2.0.0`)
   - `### Added`, non-breaking `### Changed` or `### Deprecated` entries → suggest a **minor** bump
     (e.g. `1.0.0 → 1.1.0`)
   - Only `### Fixed` or `### Security` entries → suggest a **patch** bump (e.g. `1.0.0 → 1.0.1`)
   - Empty `[Unreleased]` → abort: nothing that a user of the gem would notice has merged since the
     last tag, so there is no release to cut

1. **Confirm the version** with the user via `AskUserQuestion`, presenting the suggested default and
   letting them override (e.g. to skip ahead, or to reclassify a change the heuristic misread).

1. **Validate the answer before it reaches a shell command,** while it is still a string returned by
   `AskUserQuestion`:

   - Must match `^\d+\.\d+\.\d+$`
   - Must be greater than the current version

   Validating first is the point — the assignment below is where a malformed value would first be
   interpreted, so a check placed after it guards every later use except the one that introduces it.

1. **Carry the confirmed version as `NEW_VERSION`.** Like `RUN_DIR`, this is a placeholder rather
   than a live variable: each Bash call runs in its own shell, so it does not survive to the next
   command. Start every later block that uses it with the assignment, and do the same for `PR`,
   `SHA` and `RUN_ID`:

   ```bash
   NEW_VERSION='<version>'   # the version the user confirmed
   ```

   The blocks write `${NEW_VERSION:?}`, which stops the command when the assignment was left out. An
   empty value would otherwise create and push a tag named `v`, which the release workflow's `v*`
   trigger accepts.

1. **Confirm the matching `vX.Y.Z` tag does not already exist,** locally or on origin:

   ```bash
   git tag --list "v${NEW_VERSION:?}"
   git ls-remote --exit-code origin "refs/tags/v${NEW_VERSION:?}"; rc=$?
   case $rc in
     0) echo 'tag exists on origin' ;;
     2) echo 'no tag on origin' ;;
     *) echo "HALT: ls-remote failed ($rc)"; exit 1 ;;
   esac
   ```

   If the tag exists on origin, abort: that version was already tagged, whether or not its gem and
   GitHub Release exist. If it exists locally but not on origin, it is most likely a leftover from
   an aborted run: confirm with the user, then `git tag -d "v${NEW_VERSION:?}"` and continue.

### Step 3: Bump the version and promote the changelog

1. **Bump `lib/fastererer/version.rb`** by editing the `VERSION` constant from the current value to
   the new one, then refresh the lockfile:

   ```bash
   bundle install              # rewrites the fastererer (X.Y.Z) pins in Gemfile.lock
   git diff -U0 Gemfile.lock   # expect exactly two fastererer (X.Y.Z) lines to change
   ```

   The `Gemfile` uses `gemspec`, so the gem is its own path dependency. CI runs bundler frozen, and
   a stale lockfile fails every job at "Set up Ruby" with exit code 16 before any test runs.

1. **Promote `[Unreleased]` in `CHANGELOG.md`:**

   - Rename the `## [Unreleased]` heading to `## [X.Y.Z] - YYYY-MM-DD` using today's date
     (`date +%Y-%m-%d`)
   - Insert a fresh empty `## [Unreleased]` heading directly above the new dated section so future
     changes have a place to land

1. **Update the version links at the bottom of the file:**

   - Repoint the existing `[Unreleased]` def to compare from the new version to `HEAD`
     (`compare/vX.Y.Z...HEAD`)
   - Add a new `[X.Y.Z]: .../compare/vPREV...vX.Y.Z` def directly below `[Unreleased]`, preserving
     the descending order of older versions

1. **Show the diff and ask** with `AskUserQuestion` whether to continue, before anything is
   committed:

   ```bash
   git diff -- lib/fastererer/version.rb Gemfile.lock CHANGELOG.md
   ```

### Step 4: Commit, push, open pull request, wait for CI, merge

1. **Check that `main` has not moved** since the changelog was reconciled:

   ```bash
   git fetch origin main || exit 1
   [ "$(git branch --show-current)" = main ] &&
     [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] ||
     { echo 'HALT: main is not level with origin/main'; exit 1; }
   ```

   When origin has moved, a change merged that the changelog may not record: show the user what
   merged, and with their go-ahead restore the three modified files, by name, with `git restore` and
   start again from preflight.

1. **Check for a leftover release branch,** local or remote, from an attempt that did not finish:

   ```bash
   git branch --list "release-v${NEW_VERSION:?}"
   git ls-remote --exit-code origin "refs/heads/release-v${NEW_VERSION:?}"; rc=$?
   case $rc in
     0) echo 'branch exists on origin' ;;
     2) echo 'no branch on origin' ;;
     *) echo "HALT: ls-remote failed ($rc)"; exit 1 ;;
   esac
   ```

   If either exists, ask the user via `AskUserQuestion` whether to delete it (and then
   `git branch -D` / `git push origin --delete`) or to abort so they can inspect it. Do not delete
   without confirmation. Once clean, create the branch:

   ```bash
   git switch -c "release-v${NEW_VERSION:?}"
   ```

1. **Commit using `/commit`,** with `Prepare v<version> release` as the suggested subject. The body
   should summarize the change types being released — the counts under each Keep a Changelog section
   heading.

1. **Build the release notes** from the new changelog section. Both the pull request and the GitHub
   Release publish them, so they are prepared once, here:

   ```bash
   ruby -e '
     ver, path = ARGV
     lines = File.readlines(path, chomp: true)
     first = lines.index { |line| line.start_with?("## [#{ver}]") }
     abort "HALT: no [#{ver}] section in #{path}" unless first
     section = lines.drop(first + 1).take_while { |line| !line.start_with?("## ") }
     joined = section.each_with_object([]) do |line, out|
       continues = line.match?(/\A\s+[^\s*-]/) && !out.last.to_s.empty?
       continues ? out[-1] += " #{line.strip}" : out << line
     end
     text = joined.join("\n").strip
     abort "HALT: the [#{ver}] section is empty" if text.empty?
     urls = lines.filter_map { |line| line.match(/\A\[([^\]#]+)\]: (\S+)\z/)&.captures }.to_h
     linked = text.gsub(/\[([^\[\]]+)\](?:\[([^\[\]]+)\])?(?![(\[])/) do |link|
       label, target = Regexp.last_match.captures
       url = urls[target || label]
       url ? "[#{label}](#{url})" : link
     end
     puts linked.gsub(/\[#(\d+)\]/, "#\\1")
   ' "${NEW_VERSION:?}" CHANGELOG.md > "$RUN_DIR/release-notes.md" || exit 1
   ```

   It takes everything between the version's heading and the next `##` heading. The changelog wraps
   its entries, and GitHub renders each line break in a pull request or release body, so each entry
   is joined onto one line. The link definitions stay behind in the file, so `[#N]` becomes a bare
   `#N`, which GitHub links by itself, and any other reference link gets its URL inline. Read the
   result: an entry holding an indented code block needs its line breaks put back.

   The script uses no dollar-digit token, because a skill's arguments are interpolated into this
   file before it runs and every such token would be replaced. Matching the heading with
   `start_with?` on a plain string means the dots in a version cannot act as wildcards.

1. **Write the pull request body** with the `Write` tool to `$RUN_DIR/pr-body.md`: a `## Summary`
   section, a `## Test plan` section and a `## Release notes preview` section holding the release
   notes.

1. **Check the text, push and open the pull request:**

   ```bash
   for f in "$RUN_DIR/pr-body.md" "$RUN_DIR/release-notes.md"; do
     .claude/skills/ship-it/scripts/scrub.sh --narrow "$f" || exit 1
   done
   [ "$(git branch --show-current)" = "release-v${NEW_VERSION:?}" ] &&
     git push -u origin HEAD &&
     gh pr create --assignee @me --title "Prepare v${NEW_VERSION:?} release" \
       --body-file "$RUN_DIR/pr-body.md"
   ```

   The scrub script catches credentials and home directory paths, and stops on an empty file. This
   repository is public, so also read both files for a private repository, client or person's name.
   Record the number in the printed URL as `PR` and pass it to every later `gh pr` command: without
   one, `gh` acts on whatever branch is checked out at that moment.

   Do not pass `--draft`: CI skips drafts, and GitHub presents the skipped jobs as passing.

1. **Wait for CI in the background,** with the Bash tool's `run_in_background`, since a foreground
   call can be cut off before CI finishes:

   ```bash
   head='<full SHA of the release commit>' event=pull_request run=
   for _ in $(seq 30); do
     run=$(gh run list --workflow ci.yml --commit "$head" --event "$event" \
       --json databaseId,conclusion \
       --jq '[.[] | select(.conclusion | IN("skipped", "cancelled") | not)][0].databaseId // empty')
     [ -n "$run" ] && break
     sleep 10
   done
   [ -n "$run" ] || { echo "no CI run found on $head"; exit 1; }
   gh run watch "$run" --exit-status
   ```

   A watch that ends without a reported result is started again, never read as a failure. On a
   reported failure, show the user the failing step from `gh run view <run id> --log-failed` and let
   them decide whether to abort or fix.

   Then read the results themselves, by the rule under "Tick a CI item only from the head commit's
   own results" in Step 7 of `.claude/skills/ship-it/SKILL.md`: `gh pr view "$PR"` must report the
   release commit as its head, and every check the ruleset on `main` requires must read `SUCCESS`.

1. **Check again that nothing else has merged,** since CI takes a while and a resumed release may be
   days old:

   ```bash
   git fetch origin main "release-v${NEW_VERSION:?}" || exit 1
   base=$(git merge-base origin/main "origin/release-v$NEW_VERSION") || exit 1
   echo "base: $base"
   git log --oneline "$base..origin/main"
   ```

   Carry the printed base to Step 6 as `<base SHA>`. Any commit listed under it would ship in this
   release without having been reconciled: show the user what merged and ask whether to go on, which
   suits internal changes only, or to stop. To record a change, close the pull request, delete the
   branch with the user's confirmation and start again from preflight.

1. **Merge using "Rebase and merge".** Use `AskUserQuestion` to confirm, giving the pull request
   number and the full SHA that passed. This is the point of no return for the version bump. Then:

   ```bash
   gh pr merge "${PR:?}" --rebase --delete-branch --match-head-commit '<approved SHA>'
   ```

   Never pass `--admin` or `--auto`. A head that moved voids the answer: stop and report it.

### Step 5: Sync local main with origin

```bash
git switch main
git pull --ff-only origin main
```

If `--ff-only` fails (local `main` diverged), surface the conflict and pause. Do not attempt to
reset; the user may have intentional local state.

### Step 6: Tag the release commit and publish

1. **Find the merged release commit.** The rebase gave it a new SHA, and `HEAD` may already be
   something newer:

   ```bash
   git fetch origin main || exit 1
   SHA=$(gh pr view "${PR:?}" --json state,mergeCommit \
     --jq 'select(.state == "MERGED") | .mergeCommit.oid') || exit 1
   git merge-base --is-ancestor "${SHA:?}" origin/main ||
     { echo "HALT: $SHA is not on origin/main"; exit 1; }
   git show "${SHA}:lib/fastererer/version.rb" | grep -qF "'${NEW_VERSION:?}'" ||
     { echo "HALT: $SHA does not carry $NEW_VERSION"; exit 1; }
   echo "$SHA"
   git log --oneline "<base SHA>..$SHA"
   ```

   The log must list the release commit and nothing else but what the user accepted before the
   merge. Anything more would ship unrecorded: show it to the user and ask. When an earlier run did
   the merge, the base was not recorded, so use `$SHA^` and check with Step 1's list that nothing
   user-facing is missing from the new section. Leave out what merged after the release by starting
   that list's loop with `git merge-base --is-ancestor "$oid" "$SHA" || continue`.

1. **Confirm CI passed on that commit.** The pull request's CI ran on another SHA, and the release
   workflow runs no specs. Run Step 4's block again in the background with `head` set to `$SHA` and
   `event=push`. Go on only when it succeeds. A newer push to `main` cancels the run, and the block
   then finds none: that is "not verified", so tell the user and ask.

1. **Confirm with the user via `AskUserQuestion` before tagging,** giving the version, the full SHA
   and CI's result on it. This is the irreversible step — pushing the tag starts the release
   workflow that publishes the gem, and a published gem version can be yanked but not deleted.
   Confirm before the tag exists, not after: a tag created and then declined lingers locally and has
   to be cleaned up by the next run. When the user declines, `main` carries a version that is not
   released: say so, and that the next `/publish-it` picks it up at this step.

1. **Create an annotated tag and push it** — the push triggers `.github/workflows/release.yml`:

   ```bash
   git tag -a "v${NEW_VERSION:?}" -m "v${NEW_VERSION:?}" "${SHA:?}" &&
     git push origin "refs/tags/v${NEW_VERSION:?}"
   ```

   Annotated tags are the convention here — every tag but the lightweight `v0.12.0` follows it, and
   `git cat-file -t vX.Y.Z` reports `tag` for an annotated tag and `commit` for a lightweight one.
   If the push fails, delete the local tag with `git tag -d "v${NEW_VERSION:?}"` before retrying.

1. **Find the release run and hand its URL to the user.** Identify the run by the commit being
   released rather than by recency, so a previous release's completed run can't be mistaken for this
   one:

   ```bash
   RUN_ID=$(gh run list --workflow=release.yml --commit "${SHA:?}" --limit=1 \
     --json databaseId --jq '.[0].databaseId // empty')
   gh run view "${RUN_ID:?}" --json url --jq '.url'
   ```

   An empty `RUN_ID` means GitHub has not registered the run yet — retry a few times, and report a
   workflow that never appears rather than waiting on it indefinitely.

1. **Start watching the run** with `run_in_background`, at the same time as the URL is handed over,
   so the user need not report the approval:

   ```bash
   gh run watch "${RUN_ID:?}" --exit-status
   ```

   `--exit-status` makes a failed publish exit non-zero; without it `gh run watch` reports the same
   success whether the run passed or failed. A watch that ends without a reported result is started
   again.

1. **Leave the `rubygems` deployment to the user.** The release job declares
   `environment: rubygems`, so the run sits at "Waiting" until a human approves it in the run's
   **Review deployments** prompt. Never approve this gate on their behalf. The human review before
   the irreversible push to RubyGems is the entire point of the gate.

1. **Verify the gem is live on RubyGems,** in the background, since a cached answer can lag:

   ```bash
   API=https://rubygems.org/api/v2/rubygems/fastererer/versions
   code=
   for _ in $(seq 20); do
     code=$(curl -sS -o /dev/null -w '%{http_code}' "$API/${NEW_VERSION:?}.json")
     [ "$code" = 200 ] && { echo "gem $NEW_VERSION is live"; exit 0; }
     sleep 15
   done
   echo "gem $NEW_VERSION not found, last answer $code"; exit 1
   ```

   If it never appears, stop and surface the discrepancy.

1. **If the workflow failed, check RubyGems first,** with the block above. When the version is
   there, as when the action timed out waiting for it to propagate, do not re-run the job: it runs
   `rake release` from the start, and pushing a version that already exists fails. Go to Step 7.
   When it is not there, show the user the failing step and ask before re-running the job, which
   needs a new approval.

### Step 7: Create the GitHub Release

1. **Build the release notes again** with Step 4's block, which overwrites the file, so a retry
   never appends a second footer to the first attempt's.

1. **Append a footer** with the compare link and the RubyGems page. URLs are assigned to variables
   first so the heredoc lines stay readable:

   ```bash
   PREV=$(git describe --tags --abbrev=0 "v${NEW_VERSION:?}^")  # nearest tag before the release
   COMPARE_URL="https://github.com/ExtractableMedia/fastererer/compare/$PREV...v$NEW_VERSION"
   GEM_URL="https://rubygems.org/gems/fastererer/versions/$NEW_VERSION"
   cat >> "$RUN_DIR/release-notes.md" <<EOF

   ---

   **Full changelog:** [${PREV}...v$NEW_VERSION]($COMPARE_URL)
   **Gem:** [fastererer $NEW_VERSION on rubygems.org]($GEM_URL)
   EOF
   ```

   Deriving `PREV` from ancestry matches how Step 1 finds the last tag, and agrees with the compare
   link Step 3 wrote into the changelog. Sorting all tags by version instead would pick the wrong
   one whenever a tag sorts above the release being cut — a pre-release, or a leftover from an
   aborted run.

1. **Create the Release:**

   ```bash
   .claude/skills/ship-it/scripts/scrub.sh --narrow "$RUN_DIR/release-notes.md" &&
     gh release create "v${NEW_VERSION:?}" --verify-tag --latest \
       --title "v${NEW_VERSION:?}" --notes-file "$RUN_DIR/release-notes.md"
   ```

   `--verify-tag` stops the command when the tag is not on origin. Without it `gh` would create one
   at the tip of `main`, which starts the release workflow without Step 6's confirmation.

1. **Verify the release saved successfully** and the body carries the expected Keep a Changelog
   section headings:

   ```bash
   BODY="$RUN_DIR/release-body.md"
   gh release view "v${NEW_VERSION:?}" --json body --jq '.body' > "$BODY" ||
     { echo 'HALT: could not read the release'; exit 1; }
   if grep -q "^### \(Added\|Changed\|Deprecated\|Removed\|Fixed\|Security\)" "$BODY"
   then
     echo "Release body contains Keep a Changelog sections"
   else
     echo "Release body is missing its changelog sections — inspect before announcing"
   fi
   ```

   Writing the body to a file first keeps a `gh` auth or network failure distinguishable from a
   missing section; piping straight into `grep` makes the two look identical. A byte-exact diff
   against the file we posted is fragile because GitHub normalizes trailing whitespace and newlines,
   so this structural check stands in for it — note that it confirms the sections are present, not
   that they came from the right version. If a section is missing, do not report success: correct
   the body with `gh release edit "v${NEW_VERSION:?}" --notes-file "$RUN_DIR/release-notes.md"`.

1. **Report the release URL** to the user as the final confirmation:

   ```bash
   gh release view "v${NEW_VERSION:?}" --json url --jq '.url'
   ```

1. **Remove the scratch directory** once the release body has been verified:

   ```bash
   case "$RUN_DIR" in
     */publish-it.????????) rm -rf -- "$RUN_DIR" ;;
     *) echo "refusing to remove an unexpected path: $RUN_DIR" ;;
   esac
   ```

   Leave it in place if the verification above failed — it holds the release notes as they were
   assembled, which is what `gh release edit` needs to correct the posted body.

## Interactive confirmations

Use `AskUserQuestion` to confirm key decision points:

- **Preflight** — Whether to continue a release an earlier run left unfinished and at which version,
  whether a version missing from RubyGems was yanked and deleting a leftover local tag
- **Step 1** — Confirm the changelog additions for merged pull requests that have no entry, the Keep
  a Changelog section each belongs under and which pull requests were judged internal
- **Step 2** — Confirm the version number, offering the suggested default as the first option, and
  deleting a leftover local tag
- **Step 3** — Confirm the `version.rb`, `CHANGELOG.md` and `Gemfile.lock` diff before it is
  committed in Step 4
- **Step 4** — Confirm whether to delete a leftover branch from an aborted run, whether to start
  over when `main` has moved and, with the SHA that passed CI, the merge of the pull request; that
  merge is the point of no return for the version bump
- **Step 6** — Confirm before creating and pushing the tag, with the SHA it goes on. The push starts
  the gated release workflow, and once a human approves the deployment the published gem can be
  yanked but not deleted. Also ask about a release commit CI has not verified, a commit that merged
  after the reconcile and any re-run of a failed release job.

## Important notes

- **Never** create a release commit directly on `main` — always go through a pull request
- **Never** force-push `main` or replace an existing tag with a new target
- **Never** approve the `rubygems` environment gate on the user's behalf — surface the run URL and
  let them approve it
- **Never** leave `main` carrying a bumped-but-untagged version without telling the user. The bump
  merges and the tag goes out in the same run; when it does not, the next run's preflight finds the
  unfinished release and resumes it.
- **Always** update `Gemfile.lock` alongside `lib/fastererer/version.rb` in the same commit; the
  `Gemfile` uses `gemspec`, so a stale lockfile fails every CI job at "Set up Ruby" with exit code
  16 before any test runs
- **Always** use annotated tags (`git tag -a`) — that is the convention here, and every tag but the
  lightweight `v0.12.0` follows it; `git cat-file -t vX.Y.Z` reports `tag` for an annotated tag and
  `commit` for a lightweight one
- A gem version pushed to RubyGems can be **yanked** but not deleted — double-check the version
  before Step 6
- If `[Unreleased]` is empty after reconciliation, Step 2 aborts: nothing has merged since the last
  tag that a user of the gem would notice, so there is no release to cut
- **Recording changes is `/ship-it`'s job.** Step 1 exists to catch what merged without it, not as
  the normal route — a reconcile that keeps finding gaps means branches are skipping `/ship-it`

## Example workflow

```text
$ /publish-it

Preflight: gh authenticated, on main, working tree clean, level with origin/main
v1.0.0: tag, gem and GitHub Release all present, so nothing to finish

Checking PRs merged since v1.0.0...
All user-facing PRs are represented in [Unreleased].

Reading lib/fastererer/version.rb → current 1.0.0
Reading CHANGELOG.md [Unreleased] → 2 Added, 1 Fixed
Suggested bump: 1.1.0 (minor) — override? [1.1.0]

Bumping version.rb: 1.0.0 → 1.1.0
Running bundle install → 2 Gemfile.lock pins updated
Promoting [Unreleased] → ## [1.1.0] - YYYY-MM-DD
Updating compare links

Diff preview:
[shows version.rb, CHANGELOG.md and Gemfile.lock diff]
Proceed? [Y/n]

Creating branch release-v1.1.0
Committing "Prepare v1.1.0 release"
Release notes and PR body scrubbed: clean
Opening PR #91...
Waiting for CI on 5d6e7f8 in the background...
✅ All required checks read SUCCESS on 5d6e7f8

Merge PR #91 at 5d6e7f8 with rebase-and-merge? [Y/n]
✅ Merged as abc1234

Release commit abc1234 is on origin/main and carries 1.1.0
Waiting for main's CI run on abc1234... ✅ success

Tag abc1234 as v1.1.0? This starts the gated release workflow. [Y/n]
Tagged and pushed v1.1.0

Release run queued: https://github.com/ExtractableMedia/fastererer/actions/runs/26000000
⏸️  Watching it. Please approve the `rubygems` deployment there...
✅ Workflow succeeded
✅ Gem fastererer 1.1.0 is live on RubyGems

Creating GitHub Release v1.1.0...
✅ Release created: https://github.com/ExtractableMedia/fastererer/releases/tag/v1.1.0
✅ Release body contains the expected changelog sections

🎉 Published v1.1.0!
```
