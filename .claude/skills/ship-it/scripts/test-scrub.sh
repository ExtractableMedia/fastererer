#!/usr/bin/env bash
#
# Asserts what scrub.sh blocks and what it lets through. Run it after any change to the patterns:
#
#   bash .claude/skills/ship-it/scripts/test-scrub.sh
#
# Every secret below is fake and assembled from pieces at runtime, so no token-shaped literal sits
# in this file for a scanner to flag, and no real path or account name is written into it.

scrub="$(cd "$(dirname "$0")" && pwd)/scrub.sh"
dir=$(mktemp -d) || exit 2
trap 'rm -rf "${dir}"' EXIT

me=$(id -un)
home_root="/$(printf 'Us')ers"
failed=0
n=0

# expect <exit code> <description> <line> [--narrow | --cleared <cleared-lines file content>]
expect() {
  n=$((n + 1))
  printf '%s\n' "$3" >"${dir}/case-${n}"
  case "${4-}" in
    --narrow) bash "${scrub}" --narrow "${dir}/case-${n}" >/dev/null 2>"${dir}/err-${n}" ;;
    --cleared)
      printf '%s\n' "$5" >"${dir}/cleared-${n}"
      bash "${scrub}" "${dir}/case-${n}" "${dir}/cleared-${n}" >/dev/null 2>"${dir}/err-${n}" ;;
    *) bash "${scrub}" "${dir}/case-${n}" >/dev/null 2>"${dir}/err-${n}" ;;
  esac
  rc=$?
  if [ "${rc}" -ne "$1" ]; then
    echo "FAIL: $2 (expected $1, got ${rc})"
    failed=1
  fi
}

# secret <description> <line> [--narrow]: exit 1 from the secret pass, not the identifying one, so a
# case cannot pass through an email or host term that happens to match the same line
secret() {
  expect 1 "$@"
  command grep -q 'secret-shaped hits above' "${dir}/err-${n}" || {
    echo "FAIL: $1 (not caught by the secret pass)"
    failed=1
  }
}

x16=AAAABBBBCCCCDDDD
x36="${x16}${x16}EEEE"

# Secrets block.
secret 'quoted JSON token key' "\"GEM_HOST_$(printf 'TO')KEN\": \"abc123\""
secret 'backticked key' "\`api_$(printf 'ke')y\`: abc123"
secret 'table cell' "| pass$(printf 'wo')rd | hunter2 |"
secret 'escaped underscore' "api\\_$(printf 'ke')y: abc123"
secret 'PASSWD assignment' "PASS$(printf 'WD')=abc123"
secret 'AWS secret key' "aws_secret_access_$(printf 'ke')y = abc123"
secret 'basic auth header' "Authorization: $(printf 'Ba')sic dXNlcjpwYXNz"
secret 'Anthropic key' "$(printf 'sk')-ant-api03-${x36}"
secret 'OpenAI project key' "$(printf 'sk')-proj-${x36}"
secret 'Google key' "$(printf 'AI')za${x36}"
secret 'GitLab token' "$(printf 'gl')pat-${x36}"
secret 'npm token' "$(printf 'np')m_${x36}"
secret 'AWS temporary key id' "$(printf 'AS')IA${x16}"
secret 'AWS key id' "$(printf 'AK')IA${x16}"
secret 'SendGrid key' "$(printf 'S')G.${x16}.${x16}"
secret 'GitHub token' "$(printf 'gh')p_${x36}"
secret 'Slack token' "$(printf 'xo')xb-${x16}"
secret 'JWT' "$(printf 'ey')J${x16}.${x16}.sig"
secret 'private key header' "-----BEGIN RSA $(printf 'PRI')VATE KEY-----"
secret 'password in a URL' "postgres://app:$(printf 'hu')nter2@db.example.com/app"
secret 'password in an HTTPS URL' "https://deploy:$(printf 'hu')nter2@git.example.com/x"
secret 'Rails secret key base' "SECRET_$(printf 'KE')Y_BASE=${x36}"
secret 'Rails master key' "RAILS_MASTER_$(printf 'KE')Y=${x36}"
secret 'table cell naming a password' "| DATABASE_PASS$(printf 'WO')RD | hunter2 |"
secret 'table cell naming a master key' "| RAILS_MASTER_$(printf 'KE')Y | ${x36} |"
secret 'backticked table key cell' "| \`SECRET_KEY_$(printf 'BA')SE\` | ${x36} |"
secret 'bold table key cell' "| **Pass$(printf 'wo')rd** | hunter2x |"
secret 'double-quoted table key cell' "| \"pass$(printf 'wo')rd\" | hunter2x |"
secret 'single-quoted table key cell' "| 'PASS$(printf 'WO')RD' | hunter2x |"
# Accepted false positive: a bare backticked file name holding a key word reads as a key cell
secret 'summary row locating a key-named file' "| F4 | Low | Accuracy | d | \`au$(printf 'th').md\` | open |"
secret 'credential after an invalid byte' "x $(printf '\377') api_$(printf 'ke')y: abc123"
secret 'empty-user Redis URL' "$(printf 're')diss://:${x16}@host.example:6380"
secret 'slash in a database password' "$(printf 'pos')tgres://u:pa/${x16}@db.example/app"
secret 'Heroku token' "$(printf 'HR')KU-${x36}"
secret 'DigitalOcean token' "$(printf 'do')p_v1_$(printf 'a1%.0s' $(seq 1 32))"
secret 'Linear key' "$(printf 'li')n_api_${x36}"
secret 'CircleCI token' "$(printf 'CC')IPAT_${x36}"
secret 'ApiKey authorization header' "Authorization: $(printf 'Api')Key ${x16}"
secret 'pepper assignment' "$(printf 'pep')per: ${x16}"
secret 'access id assignment' "spaces_access_$(printf 'i')d = ${x16}"
secret 'bearer key with a colon' "$(printf 'bea')rer: ${x16}"
secret 'PGP private key block' "-----BEGIN PGP $(printf 'PRI')VATE KEY BLOCK-----"
secret 'Slack webhook URL' "https://$(printf 'ho')oks.slack.com/services/T0/B0/${x16}"
secret 'Discord webhook URL' "$(printf 'dis')cord.com/api/$(printf 'web')hooks/1/${x16}"
secret 'Slack app-level token' "$(printf 'xa')pp-1-${x16}"
secret 'Stripe webhook signing secret' "$(printf 'wh')sec_${x16}${x16}"

hex48=$(printf 'ab12%.0s' $(seq 1 12))
secret 'RubyGems key' "used $(printf 'ruby')gems_${hex48} here"
secret 'raw authorization header' "curl -H \"Authori$(printf 'za')tion: abc123xyz789\""
secret 'authorization header hash' "headers['Authori$(printf 'za')tion'] = 'abc123xyz'"
secret 'authorization split over two lines' "Authori$(printf 'za')tion: Bearer
abc123xyz789"
secret 'environment index' "ENV[\"API_$(printf 'TO')KEN\"] = \"abc123xyz\""
secret 'conditional environment index' "ENV['DB_PASS$(printf 'WO')RD'] ||= 'hunter2x'"
secret 'symbol index' "config[:pass$(printf 'wo')rd] = \"hunter2x\""
secret 'suffixed key' "DB_PASS$(printf 'WO')RD_PROD=hunter2x"
secret 'numbered key' "PASS$(printf 'WO')RD1=hunter2x"
secret 'plural key' "$(printf 'to')kens: abc123"
secret 'spaced key' "API $(printf 'ke')y: abc123xyz"
secret 'spaced key in a table' "| API $(printf 'ke')y | abc123xyz |"
secret 'passphrase' "$(printf 'pass')phrase: hunter2x"
secret 'short password variable' "DB_$(printf 'PA')SS=hunter2x"
secret 'short password key' "  $(printf 'pa')ss: hunter2x"
secret 'signing key' "signing_$(printf 'ke')y=abc123"
secret 'bold label' "**pass$(printf 'wo')rd**: hunter2x"
secret 'password option' "mysql --pass$(printf 'wo')rd hunter2x"
secret 'token option' "cmd --$(printf 'to')ken abc123xyz"
secret 'curl user option' "curl -u admin:$(printf 'hu')nter2x https://example.com"
secret 'netrc line' "machine h.example.com login me pass$(printf 'wo')rd hunter2x"
secret 'XML element' "<pass$(printf 'wo')rd>hunter2x</pass$(printf 'wo')rd>"
secret 'Bundler credential' "BUNDLE_GEMS__EXAMPLE__COM: \"abcd1234:$(printf 'ef')567890\""
secret 'Bundler config command' "bundle config gems.example.com abcd1234:$(printf 'ef')567890"
secret 'Stripe test key' "$(printf 'sk')_test_${x16}"
secret 'PyPI token' "$(printf 'py')pi-${x36}"
secret 'Docker token' "$(printf 'dc')kr_pat_${x16}"
secret 'Hugging Face token' "$(printf 'hf')_${x36}"
secret 'Vault token' "$(printf 'hv')s.${x36}"
secret 'Slack browser token' "$(printf 'xo')xc-${x16}"
secret 'Shopify token' "$(printf 'sh')pat_$(printf 'a1%.0s' $(seq 1 16))"
secret 'signed URL' "https://b.example.com/x?X-Amz-$(printf 'Sig')nature=abc"
secret 'key after a literal newline escape' "x\\n$(printf 'AK')IA${x16}"
secret 'percent-encoded assignment' "pass$(printf 'wo')rd%3Dhunter2x"
secret 'curly-quoted key' "$(printf '\342\200\234')pass$(printf 'wo')rd$(printf '\342\200\235'): x"
secret 'environment fetch with a default' "ENV.fetch(\"API_$(printf 'TO')KEN\", \"abc123xyz\")"
secret 'environment store' "ENV.store('DB_PASS$(printf 'WO')RD', 'hunter2x')"
secret 'basic_auth call' "http.basic_auth 'admin', '$(printf 'hu')nter2x'"
secret 'hyphenated key suffix' "pass$(printf 'wo')rd-prod: hunter2x"
secret 'camel-case key suffix' "$(printf 'to')kenValue: \"abc123\""
secret 'session cookie' "Coo$(printf 'ki')e: _session=abc123"
secret 'password option continued on the next line' "mysql --pass$(printf 'wo')rd \\
  hunter2x"
secret 'short password key after a carriage return' "x$(printf '\r')$(printf 'pa')ss: hunter2x"

# A cleared line is skipped only as an exact match, and only in the secret pass.
api_line="api_$(printf 'ke')y: abc123"
expect 0 'cleared secret line' "${api_line}" --cleared "${api_line}"
secret 'secret line beside a cleared one' "${api_line}
pass$(printf 'wo')rd: other" --cleared "${api_line}"
expect 2 'blank line in the cleared file' "${api_line}" --cleared "${api_line}

"
expect 1 'cleared identifying line still blocks' "${home_root}/someone/code" \
  --cleared "${home_root}/someone/code"

label="pass$(printf 'wo')rd:"
secret 'cleared label does not clear the value after it' "${label}
hunter2x" --cleared "${label}"
expect 0 'label cleared together with its value' "${label}
hunter2x" --cleared "${label} >> hunter2x"

# shows <description> <text>: the value hunter2x sits below its label, so the report has to print it
shows() {
  secret "$1" "$2"
  command grep -q hunter2x "${dir}/err-${n}" || {
    echo "FAIL: $1 (the value is not shown)"
    failed=1
  }
}
nbsp=$(printf '\302\240')
fence=$(printf '%.0s`' 1 2 3)
shows 'value in a code fence' "${label}
${fence}
hunter2x
${fence}"
shows 'value after a blank line in a code fence' "${label}

${fence}

hunter2x"
shows 'value after a line continuation' "PASS$(printf 'WO')RD=\\
hunter2x"
shows 'value in a multi-line array' "$(printf 'to')kens: [
  \"hunter2x\"
]"
shows 'second item of a list' "$(printf 'to')kens:
- first
- hunter2x"
shows 'value in a heredoc' "$(printf 'to')ken = <<~TEXT
  hunter2x"
shows 'value in parentheses' "pass$(printf 'wo')rd = (
  'hunter2x')"
shows 'value in a YAML block scalar' "${label} |2
  hunter2x"
shows 'value after a line break tag' "${label}<br>
hunter2x"
shows 'value after an encoded separator' "pass$(printf 'wo')rd%3D
hunter2x"
shows 'value after an authorization scheme' "Authori$(printf 'za')tion: Token
hunter2x"
shows 'value after a non-breaking space' "${label}${nbsp}
hunter2x"
shows 'value below a comment' "${label}
# set in CI
hunter2x"
shows 'value in a comment' "${label}
# hunter2x"
shows 'value below a trailing comment' "${label} # set in CI
hunter2x"
shows 'value below an option' "mysql --pass$(printf 'wo')rd \\
  hunter2x"
shows 'body of a private key' "-----BEGIN $(printf 'PRI')VATE KEY-----
hunter2x"

# Identifying text blocks.
expect 1 'home path' "${home_root}/someone/code"
expect 1 'account name as path' "/${me}/code"
expect 1 'file URL to a home path' "file://${home_root}/someone/x"
expect 1 'private var folders' '/private/var/folders/ab/T/x'
expect 1 'Bonjour hostname' 'Someones-MacBook-Pro.local'
expect 1 'local host with port' 'http://devbox.local:3000'
expect 1 'local host in prose' 'ssh to devbox.local now'
expect 1 'local host whose last label before .local is env' 'a build.env.local host'
expect 1 'local host beside a dotenv local file' 'load .env.local and ssh to devbox.local'
expect 1 'machine name as a dotenv environment' 'copy .env.devbox.local over'
expect 1 'unlisted dotenv environment' 'load .env.qa.local first'
expect 1 'corp host after a dotenv local file' 'see .env.local.corp'
expect 1 'address after a dotenv local file' '.env.local@acme-private.com'
expect 1 'local host named zone' 'ssh to zone.local now'
expect 1 'local host whose name ends in time.zone' 'a mytime.zone.local host'
expect 1 'unlisted placeholder' "${home_root}/<${me}>/x"
expect 1 'real path beside a placeholder' "${home_root}/<name>/x and ${home_root}/someone/y"
expect 1 'private IP' 'thing at 192.168.1.4 here'
expect 1 'email address' 'someone@company.io'
expect 1 'home path in narrow mode' "${home_root}/someone/code" --narrow
secret 'secret in narrow mode' "\"$(printf 'TO')KEN\": \"abc123\"" --narrow
expect 1 'Linux home path' '/home/someone/code'
expect 1 'private tmp path' '/private/tmp/x'
expect 1 'mounted volume path' '/Volumes/Data/x'
expect 1 'root home path' '/root/x'
expect 1 'WSL path' '\\wsl$\Ubuntu\x'
expect 1 'LAN host' 'ssh to nas.lan now'
expect 1 'ten-dot address' 'thing at 10.0.0.5 here'
expect 1 'one-seventy-two address' 'thing at 172.16.4.2 here'
expect 1 'account name before an @' "${me}@devbox"
expect 1 'home path after a compiler flag' "-I${home_root}/someone/include"
expect 1 'home path after a literal newline escape' "\"\\n${home_root}/someone/x\""
expect 1 'home path after an ANSI color' "$(printf '\033')[31m${home_root}/someone/x"
expect 1 'home path under a drive letter' "/c${home_root}/someone/x"
expect 1 'home path under a mount' "/mnt/c${home_root}/someone/x"
expect 1 'home path under the data volume' "/System/Volumes/Data${home_root}/someone/x"
expect 1 'home path after a doubled slash' "/${home_root}/someone/x"
expect 1 'home path in an editor URL' "vscode://file${home_root}/someone/x"
expect 1 'home path with escaped slashes' "\\${home_root}\\/someone\\/x"
expect 1 'percent-encoded home path' "%2F${home_root#/}%2Fsomeone%2Fx"
expect 1 'Windows home path' "C:\\${home_root#/}\\someone\\x"
expect 1 'doubled-backslash home path' "C:\\\\${home_root#/}\\\\someone"
expect 1 'home path without a drive' "\\${home_root#/}\\someone\\x"
expect 1 'home path after an escaped slash' "s/foo\\${home_root}/someone/"
expect 1 'doubled-backslash path below a folder' "D:\\\\data\\\\${home_root#/}\\\\someone\\\\x"
expect 1 'share path with doubled backslashes' "\\\\\\\\fileserver\\\\${home_root#/}\\\\someone\\\\x"
expect 1 'percent-encoded home path in encoded quotes' "%22%2F${home_root#/}%2Fsomeone%22"
expect 1 'home path after an encoded colon' "a%3A%2F${home_root#/}%2Fsomeone"
expect 1 'home path after a color without its escape byte' "[31m${home_root}/someone/x"
expect 1 'home path after a written-out color' "\\e[31m${home_root}/someone/x"
expect 1 'home path after a JSON color' "\\u001b[31m${home_root}/someone/x"
expect 1 'home path after a linker flag' "-Wl,-L${home_root}/someone/lib"
expect 1 'home path after a system include flag' "-isystem${home_root}/someone/include"
expect 1 'compiler flag in narrow mode' "-L/home/someone/lib" --narrow
expect 1 'account name in narrow mode' "/${me}/code" --narrow
expect 1 'session temp path' '/tmp/claude-503/x'
expect 1 'tailnet host' 'host.tail1234.ts.net'
expect 1 'shared address space' 'at 100.101.1.2 here'
expect 1 'private IPv6 address' 'at fd00::1 here'
expect 1 'address at a host that only starts like an example' 'a@example.com.acme.io'
expect 0 'private IP in narrow mode' 'thing at 192.168.1.4 here' --narrow

# Ordinary text passes.
expect 0 'Rails users path' 'app/views/users/index'
expect 0 'relative home directory' 'project/home/config.yml'
# shellcheck disable=SC2088 # the tilde is the text under test, not a path to expand
expect 0 'XDG local dir' '~/.local/share'
expect 0 'local settings file' 'settings.local.json'
expect 0 'dotenv local file for one environment' 'load .env.test.local first'
expect 0 'dotenv local file with no environment' 'see .env.local'
expect 0 'dotenv local file at the start of a line' '.env.local is loaded last'
# shellcheck disable=SC2016 # the backticks are the text under test
expect 0 'backticked dotenv local file' 'see `.env.test.local`'
expect 0 'dotenv local file in a path' 'copy config/.env.development.local'
expect 0 'dotenv local file ending a sentence' 'see .env.local.'
expect 0 'dotenv local file before a colon' 'edit .env.local: add X'
expect 0 'uppercase dotenv local file' 'LOAD .ENV.TEST.LOCAL FIRST'
expect 0 'dotenv local file in narrow mode' 'load .env.test.local first' --narrow
expect 0 'Rails duration' 'expire in 10.years'
expect 0 'Rails time zone call' 'use Time.zone.local(2026, 1, 1)'
expect 0 'Rails time zone call in narrow mode' 'call Time.zone.local' --narrow
expect 0 'home variable' "\$$(printf 'HO')ME/.zshrc"
expect 0 'Homebrew prefix variable' "\$$(printf 'HO')MEBREW_PREFIX/bin"
expect 0 'SSH remote' 'git@github.com:owner/repo.git'
expect 0 'example address' 'you@example.com'
expect 0 'summary row with a key word in a description' "| F3 | 🟠 High | Security | Token handling is unclear | ✅ |"
expect 0 'table header row' "| Finding | Type | Category | Description | Status |"
expect 0 'listed placeholder' "${home_root}/<name>/x"
expect 0 'version number' 'version 10.2'
expect 0 'word containing sk-' 'task-management-improvements-for-everyone'
expect 0 'author label' 'the author: someone'
expect 0 'npm registry URL with a port' 'https://registry.npmjs.org:443/@scope/pkg'
expect 0 'Rails foreign key option' 'foreign_key: :user_id'
expect 0 'Redis URL with no password' 'redis://localhost:6379/1'
expect 0 'review table row naming a credential' '| F4 | High | Security | Rotate the OAuth token | open |'
expect 0 'prose about a pepper grinder' 'a pepper grinder'
expect 0 'web URL with a users path' 'https://api.example.com/users/1'
expect 0 'versioned users path' 'app/v/users/index'
expect 0 'token option in prose' 'pass the --token flag'
expect 0 'container user option' 'docker run -u 1000:1000 app'
expect 0 'test summary' 'All specs pass: 113 cases'
expect 0 'commit SHA' 'fixed in 0123456789abcdef0123456789abcdef01234567'
expect 0 'file reference naming a key word' 'see lib/token.rb:12'
expect 0 'environment fetch without a default' "ENV.fetch('API_$(printf 'TO')KEN')"
expect 0 'cookie in prose' 'the cookie: a small file'
expect 0 'email in narrow mode' 'someone@company.io' --narrow

# refuse <message> <description> <argument>...: exit 2 for the reason named, run from the directory
# that holds the files, so a relative name reaches the script as written
refuse() {
  n=$((n + 1))
  message=$1 description=$2
  shift 2
  (cd "${dir}/files" && bash "${scrub}" "$@") >/dev/null 2>"${dir}/err-${n}"
  rc=$?
  if [ "${rc}" -ne 2 ] || ! command grep -qF -- "${message}" "${dir}/err-${n}"; then
    echo "FAIL: ${description} (expected 2 and '${message}', got ${rc})"
    failed=1
  fi
}

mkdir "${dir}/files" "${dir}/files/directory"
printf 'plain\n' >"${dir}/files/plain"
printf '%s\n' "${api_line}" >"${dir}/files/hit"
printf '%s\n' "${api_line}" >"${dir}/files/-v"
printf '%s/someone\n' "${home_root}" >"${dir}/files/ lead"
printf '%s/someone\n' "${home_root}" >"${dir}/files/touch PWNED|"
printf 'plain\n' >"${dir}/files/a=b"
: >"${dir}/files/empty"
printf 'a\000b\n' >"${dir}/files/nul"

refuse usage 'no argument'
refuse usage 'empty argument' ''
refuse usage 'two files in narrow mode' --narrow plain hit
refuse usage 'three arguments' plain /dev/null hit
refuse 'is empty' 'empty file' empty
refuse 'is missing' 'missing file' no-such-file
refuse 'not a regular file' 'directory' directory
refuse 'not a regular file' 'standard input' /dev/stdin
refuse 'not a regular file' 'standard input as the cleared file' hit /dev/stdin
refuse 'is missing' 'missing cleared file' plain no-such-file
refuse 'cleared file is the file' 'cleared file equal to the checked file' plain plain
refuse 'NUL bytes' 'NUL bytes' nul

ln -s /dev/stdin "${dir}/files/link"
n=$((n + 1))
bash "${scrub}" "${dir}/files/link" <"${dir}/files/hit" >/dev/null 2>&1 && {
  echo 'FAIL: a link to standard input passed'
  failed=1
}
n=$((n + 1))
GREP_OPTIONS=-H bash "${scrub}" "${dir}/files/hit" >/dev/null 2>&1
[ $? -eq 1 ] || {
  echo 'FAIL: GREP_OPTIONS changed the result'
  failed=1
}

# named <exit code> <file name>: a name a shell, grep, awk or perl could misread is still checked
named() {
  n=$((n + 1))
  (cd "${dir}/files" && bash "${scrub}" "$2") >/dev/null 2>&1
  rc=$?
  if [ "${rc}" -ne "$1" ]; then
    echo "FAIL: file named '$2' (expected $1, got ${rc})"
    failed=1
  fi
}
named 1 -v
named 1 ' lead'
named 1 'touch PWNED|'
named 0 a=b
[ ! -e "${dir}/files/PWNED" ] || {
  echo 'FAIL: a file name was run as a command'
  failed=1
}

[ "${failed}" -eq 0 ] && echo "test-scrub: all ${n} cases passed"
exit "${failed}"
