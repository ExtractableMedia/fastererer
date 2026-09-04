#!/usr/bin/env bash
#
# Checks a file for anything that must not reach a public pull request.
#
# Usage: scrub.sh <file> [cleared-lines-file]
#        scrub.sh --narrow <file>
#
# Exit 0: clean. Exit 1: hits, printed to stderr. Exit 2: the check itself failed, so nothing was
# checked; treat it as a block, never as clean. An empty file, a device or pipe and a file holding
# NUL bytes (UTF-16, say) all exit 2, since none of them can be checked.
#
# Secret-shaped hits block the post and go to the user, never rewritten: rewriting a credential
# hides the evidence without rotating it. A hit prints its whole line, secret included, so it also
# lands in the session transcript. Identifying hits (home and temp paths, private hosts and
# addresses, email addresses, the account name as a path segment or address) are rewritten in the
# file and the script is run again.
#
# --narrow runs the secret pass and the path terms only. It is for text written in the session from
# the diff (a pull request title or body, a commit message), where email addresses and hostnames are
# routine and a home path or a credential is still never acceptable. Such text can be reworded, so
# it takes no cleared file.
#
# The cleared file holds lines the user said are not credentials, one per line, verbatim as printed
# after the "<file>:<line>:" prefix. A hit is cleared only by an exact match, so an edited or
# appended line is put back in front of the user. A line that ends at its label is printed, and has
# to be cleared, together with the lines after it, where the value would be. Only secret hits can be
# cleared. Keep one cleared file per checked file.
#
# Deliberate exemptions, so that quoting ordinary code does not block a post: the shell's home
# variable, the placeholders /Users/<user>, <name> and <username>, git@ remotes, example.com, .org
# and .net addresses, dotenv names such as .env.test.local and Rails's Time.zone.local.
#
# Known gaps, left to the reader: a bare secret with no key beside it and no known prefix (an AWS
# secret key, a UUID), a token split over two lines, a secret named only in prose ("the password is
# ..."), in a table cell of several words or under a dotted key (password.prod), a short password of
# letters alone after a command-line option, a bare ~account and the name of a private repository,
# client or person.
#
# After changing a pattern, run test-scrub.sh beside this file.

fail() {
  echo "scrub FAILED: $1" >&2
  exit 2
}

report() {
  printf '%s\n' "$1" | while IFS= read -r hit; do printf '%s:%s\n' "${file}" "${hit}"; done >&2
}

narrow=
if [ "${1-}" = --narrow ]; then
  narrow=1
  shift
fi
if [ -z "${1-}" ] || [ $# -gt 2 ] || { [ -n "${narrow}" ] && [ $# -gt 1 ]; }; then
  echo 'usage: scrub.sh <file> [cleared-lines-file] | scrub.sh --narrow <file>' >&2
  exit 2
fi
file=$1
cleared=${2:-/dev/null}

# Bytes, not characters: in a UTF-8 locale grep silently skips a line holding invalid UTF-8
export LC_ALL=C
# macOS grep takes options from it that drop the line numbers or the output itself
unset GREP_OPTIONS

# A path that starts with ./ or / cannot be read as an option or an awk assignment
case "${file}" in /*) ;; *) file=./${file} ;; esac
case "${cleared}" in /*) ;; *) cleared=./${cleared} ;; esac

# By name as well as by type: /dev/stdin redirected from a regular file passes -f, and a second read
# of it finds nothing
case "${file}" in /dev/*) fail "${file} is not a regular file" ;; esac
case "${cleared}" in
  /dev/null) ;;
  /dev/*) fail "${cleared} is not a regular file" ;;
  *) [ -f "${cleared}" ] || fail "${cleared} is missing or not a regular file" ;;
esac
[ -f "${file}" ] || fail "${file} is missing or not a regular file"
[ -s "${file}" ] || fail "${file} is empty"
[ -r "${file}" ] || fail "cannot read ${file}"
[ -r "${cleared}" ] || fail "cannot read ${cleared}"
[ ! "${file}" -ef "${cleared}" ] || fail 'the cleared file is the file being checked'
if command grep -qx '[[:space:]]*' "${cleared}"; then
  fail "${cleared} has a blank line, so it was written wrong"
fi
[ "$(tr -d '\000' <"${file}" | wc -c)" -eq "$(cat <"${file}" | wc -c)" ] ||
  fail "${file} holds NUL bytes or cannot be read twice"

# Escaped before it enters the pattern, since an account name can hold regex metacharacters
me=$(id -un | sed 's/[][\.*^$+?(){}|/]/\\&/g')
[ -n "${me}" ] || fail 'could not read the account name'

paths='(^|[^a-z0-9._/~-])(/users/|/home/|/private/tmp/|/private/var/|/var/folders/'
paths="${paths}"'|/volumes/|/root/|/tmp/claude-)'
paths="${paths}"'|file:/+(users|home)/|(^|[^a-z0-9])-users-|\\wsl'
paths="${paths}"'|(^|[^a-z0-9._-])([a-z]:)?\\(users|documents and settings)\\[^[:space:]]'
paths="${paths}"'|~[a-z_][a-z0-9_-]*/|[a-z0-9-]\.(internal|corp|lan)([^a-z0-9_-]|$)'
paths="${paths}"'|[a-z0-9-]\.local(:[0-9]+|[^a-z0-9_.-]|\.([^a-z]|$)|$)'
paths="${paths}|/${me}(/|\$)"
hosts='(^|[^0-9.])(10(\.[0-9]{1,3}){3}|127(\.[0-9]{1,3}){3}|192\.168(\.[0-9]{1,3}){2}'
hosts="${hosts}"'|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])(\.[0-9]{1,3}){2}'
hosts="${hosts}"'|172\.(1[6-9]|2[0-9]|3[01])(\.[0-9]{1,3}){2})([^0-9]|$)'
hosts="${hosts}"'|(^|[^0-9a-z:])f[cd][0-9a-f]{2}:[0-9a-f:]*:[0-9a-f]'
hosts="${hosts}"'|[a-z0-9-]\.(ts\.net|home\.arpa|rds\.amazonaws\.com)([^a-z0-9_-]|$)'
ident="${paths}|${hosts}|(^|[^a-z0-9._%+-])${me}@"
ident="${ident}|[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}"
[ -z "${narrow}" ] || ident=${paths}

s='[[:space:]]'
cr=$'\r'
q="[\"'\`]"
keys='api\\?[ _-]?key|access\\?[ _-]?(key|id)'
keys="${keys}"'|(secret|master|private|signing|encryption|deploy|account)\\?[ _-]?key(\\?_base)?'
keys="${keys}"'|secret|token|passw(or)?d|passphrase|pgpass|_pass|pwd|credential'
keys="${keys}"'|auth(orization)?|bearer|pepper'
schemes='postgres(ql)?|mysql2?|rediss?|amqps?|mongodb(\+srv)?'
secrets='-----begin [a-z ]*private key( block)?-----|putty-user-key-file'

# A key, however it is quoted, indexed or suffixed, then : or = or ||=
secrets="${secrets}|(${keys})s?(value|[_-][a-z0-9_-]+|[0-9]+)?[]\"'\`\\\\*]*${s}*([|]{2})?[:=]"
secrets="${secrets}|(^|${cr})${s}*${q}?pass${q}?${s}*[:=]${s}*[^[:space:]]"
secrets="${secrets}|(^|[^a-z0-9])pass=[^[:space:]]"
secrets="${secrets}|\\|[[:space:]*\`\"']*[a-z0-9_.-]*(${keys})[a-z0-9_.-]*[[:space:]*\`\"']*\\|"
secrets="${secrets}${s}*[^|[:space:]]"
secrets="${secrets}|bundle_[a-z0-9_]*__(com|org|net|io|dev|sh)${q}?${s}*[:=]"
secrets="${secrets}|bundle config${s}.*${s}[^[:space:]:]+:[^[:space:]/]"
secrets="${secrets}|(fetch|store)[ (]+${q}[^\"']*(${keys})[^\"']*${q}${s}*,${s}*${q}[^\"'[:space:]]"
secrets="${secrets}|basic_auth[ (]+${q}[^\"']+${q}${s}*,${s}*${q}[^\"'[:space:]]"
secrets="${secrets}|cookie:${s}*[^[:space:]=;]+=[^[:space:];]"

# Credentials on a command line, in a .netrc line and in XML
secrets="${secrets}|(^|${s})--?(password|passwd|token|secret|api-key)${s}+${q}?"
secrets="${secrets}([^[:space:]]*[0-9]|[^[:space:]]{12,}|\\\\${s}*\$)"
secrets="${secrets}|(curl|wget)${s}.*(-u|--user)[[:space:]=]*${q}?[^[:space:]:]+:[^[:space:]]"
secrets="${secrets}|machine${s}+[^[:space:]]+${s}+login${s}.*password${s}+[^[:space:]]"
secrets="${secrets}|<(password|passwd|token|secret|api_?key)>[^<]+</"

# Credentials in a URL
secrets="${secrets}"'|[a-z][a-z0-9+.-]*://[^[:space:]/@:]*:[^[:space:]/@]+@'
secrets="${secrets}|(${schemes})://[^[:space:]@/]*:[^[:space:]@]+@"
secrets="${secrets}"'|x-amz-signature=|hooks\.slack\.com/services/|discord(app)?\.com/api/webhooks/'

# Issued tokens, by their prefix
secrets="${secrets}"'|rubygems_[a-f0-9]{48}|npm_[a-z0-9]{36}|pypi-[a-z0-9_-]{16,}|dckr_pat_'
secrets="${secrets}"'|gh[pousr]_[a-z0-9]{30,}|github_pat_[a-z0-9_]{20,}'
secrets="${secrets}"'|gl(pat|dt|rt|ptt|cbt|soat|ft|agent)-[a-z0-9_-]{20,}|atatt3x|ntn_[a-z0-9]{40,}'
secrets="${secrets}"'|(^|[^a-z0-9])(akia|asia)[0-9a-z]{16}([^0-9a-z]|$)'
secrets="${secrets}"'|(^|[^a-z0-9])aiza[0-9a-z_-]{35}|gocspx-[a-z0-9_-]{20,}'
secrets="${secrets}"'|ya29\.[a-z0-9_-]{20,}'
secrets="${secrets}"'|do[opr]_v1_[a-f0-9]{64}|hrku-[a-z0-9_-]{20,}|hvs\.[a-z0-9_-]{20,}|\.atlasv1\.'
secrets="${secrets}"'|xox[a-z][.-][a-z0-9.-]{10,}|xapp-[0-9]-[a-z0-9-]{10,}'
secrets="${secrets}"'|[sr]k_(live|test)_[a-z0-9]{10,}|whsec_[a-z0-9]{20,}'
secrets="${secrets}"'|shp(at|ca|pa|ss)_[a-f0-9]{32}'
secrets="${secrets}"'|(^|[^a-z0-9])sk-(ant-|proj-)?[a-z0-9_-]{20,}|(^|[^a-z0-9])hf_[a-z0-9]{30,}'
secrets="${secrets}"'|(^|[^a-z0-9])gsk_[a-z0-9]{40,}|(^|[^a-z0-9])xai-[a-z0-9]{40,}'
secrets="${secrets}"'|sg\.[a-z0-9_-]{16,}\.[a-z0-9_-]{16,}|(^|[^a-z0-9])key-[0-9a-f]{32}'
secrets="${secrets}"'|(^|[^a-z0-9])(sk|ac)[0-9a-f]{32}([^0-9a-z]|$)|[0-9]{8,10}:aa[a-z0-9_-]{33}'
secrets="${secrets}"'|ccipat_[a-z0-9_]{20,}|lin_(api|oauth)_[a-z0-9]{32,}|dapi[a-f0-9]{32}'
secrets="${secrets}"'|nrak-[a-z0-9]{27}|sntry[su]_[a-z0-9+/=_-]{20,}'
secrets="${secrets}"'|pmak-[a-f0-9]{24}|age-secret-key-1'
secrets="${secrets}"'|eyj[a-z0-9_-]{8,}\.[a-z0-9_-]{8,}\.|bearer[[:space:]]+[a-z0-9._~+/=-]{16,}'

# The secret pass runs on the file and again on a decoded copy, where a percent-encoded separator, a
# curly quote, a non-breaking space or a literal \n would otherwise hide a match. Branch on grep's
# own status: 1 is clean, above 1 is a failed read. `command grep` bypasses a wrapper that might
# honor ignore files, and these artifacts are untracked.
raw_hits=$(command grep -ainE -e "${secrets}" <"${file}")
[ $? -le 1 ] || fail "grep could not read ${file}"
decoded=$(perl -pe 's{\xe2\x80[\x98\x99\x9c\x9d]}{"}g; s{\xc2\xa0}{ }g; s{\\[nrt]}{ }g;
                    s{%3a}{:}gi; s{%3d}{=}gi; s{%40}{\@}g; s{%2f}{/}gi' <"${file}") ||
  fail "could not decode ${file}"
decoded_hits=$(printf '%s\n' "${decoded}" | command grep -ainE -e "${secrets}")
[ $? -le 1 ] || fail "grep could not read the decoded ${file}"

# A line that ends at its label is shown with the lines after it, through the paragraph that holds
# the first line that is neither a code fence nor a comment, so clearing the label never clears a
# value the user did not see
shown=$(perl -e 'my @l = <STDIN>; chomp @l;
                 my $pad = qr/(?:[\s"\047`*|>\\\[({-]|\xc2\xa0|\xe2\x80[\x98-\x9d]|<br\s*\/?>)*/i;
                 for my $i (0 .. $#l) {
                   my $line = $l[$i];
                   if ($line =~ /(?:[:=]|%3[ad]|[:=]\s*[|>][0-9+-]+|\b(?:bearer|basic|token|apikey)
                                   |<<[~-]?["\047]?\w+["\047]?|-----begin\ .*-----|\\)
                                 $pad(?:\s\#.*)?$/ix) {
                     my $value;
                     for my $next (@l[$i + 1 .. $#l]) {
                       if ($next !~ /\S/) { last if $value; next }
                       $line .= " >> $next";
                       $value ||= $next !~ /^\s*(?:```|~~~|\#)/;
                     }
                   }
                   print "$line\n";
                 }' <"${file}") || fail "could not prepare ${file}"
# A hit with no line number, or whose line is not shown, would be dropped, so either one fails
found=$(awk 'FILENAME == ARGV[1] { ok[$0]; next }
             FILENAME == ARGV[2] && $0 == "" { next }
             FILENAME == ARGV[2] { if ($0 !~ /^[0-9]+:/) bad = 1
                                   split($0, hit, ":"); want[hit[1]]; next }
             FNR in want { seen[FNR]; if (!($0 in ok)) print FNR ":" $0 }
             END { for (i in want) if (!(i in seen)) bad = 1
                   if (bad) exit 3 }' \
  "${cleared}" <(printf '%s\n%s\n' "${raw_hits}" "${decoded_hits}") \
  <(printf '%s\n' "${shown}")) || fail "could not match the hits to the lines of ${file}"
if [ -n "${found}" ]; then
  report "${found}"
  echo "scrub: secret-shaped hits above; show them to the user and do not post" >&2
  exit 1
fi

# The identifying pass runs on two copies, since normalizing can also hide a path that the text as
# written shows. In both, the exempt forms are removed, so a real path beside a placeholder on the
# same line still fires. A dotenv name takes only a listed environment, since a free-form one could
# be a machine name, and its edges mirror the .local host term's so that nothing after it loses the
# character another term needs. The same edges bound Time.zone.local, a Rails call no host is named
# after.
# shellcheck disable=SC2016 # the dollar signs are perl's
exempt='s{/(users|home)/<(user|name|username)>}{<home>}gi;
        s{-users-<(user|name|username)>}{<home>}gi;
        s{(^|[^a-z0-9._%+-])git\@}{$1<git>}gi;
        s{(^|[^a-z0-9_.\x80-\xff-])
          \.env(\.(development|dev|test|production|prod|staging|ci))?
          \.local(?![a-z0-9_\@-]|:[0-9]|\.[a-z0-9])}{$1<dotenv>}gix;
        s{(^|[^a-z0-9_.\x80-\xff-])time\.zone
          \.local(?![a-z0-9_\@-]|:[0-9]|\.[a-z0-9])}{$1<time>}gix;
        s{[a-z0-9._%+-]+\@example\.(com|org|net)(?![a-z0-9-]|\.[a-z0-9])}{<example>}gi;'
# The second copy first normalizes whatever can hide a home path: percent-encoding, ANSI colors with
# or without their escape byte, escaped slashes, doubled backslashes, a compiler flag, a mount or
# drive prefix and a non-web URL scheme. A web URL is left alone, since /users/ is an ordinary path
# there. A decoded control character becomes a space, so line numbers are unchanged.
# shellcheck disable=SC2016 # the dollar signs are perl's
normalize='s{%([0-9a-f]{2})}{my $c = hex $1; $c < 32 ? " " : chr $c}gie;
           s{(?:\e|\\e|\\033|\\x1b|\\u001b|\^\[)\[[0-9;]*[a-z]|\[[0-9;]+m}{ }gi;
           s{\\/}{/}g; s{\\{2,}}{\\}g; s{\\[nrt](?=/)}{ }g;
           s{(^|[\s"=\047`(,])-([a-z]|isystem|isysroot|iquote|idirafter)(?=/(users|home)/)}{$1}gi;
           s{(^|[^a-z0-9._/~-])
             /(system/volumes/data|(mnt|cygdrive)/[a-z]|[a-z]|usr|var|export)
             (?=/(users|home)/)}{$1}gix;
           s{(^|[^a-z0-9])(?!https?:)[a-z][a-z0-9+.-]*://[^/\s]*(?=/(users|home)/)}{$1 }gi;
           s{(^|[^:/])//+(?=(users|home)/)}{$1/}gi;'
written=$(perl -pe "${exempt}" <"${file}") || fail "could not prepare ${file}"
normalized=$(perl -pe "${normalize} ${exempt}" <"${file}") || fail "could not prepare ${file}"
written_hits=$(printf '%s\n' "${written}" | command grep -ainE -e "${ident}")
[ $? -le 1 ] || fail "grep could not read ${file}"
normalized_hits=$(printf '%s\n' "${normalized}" | command grep -ainE -e "${ident}")
[ $? -le 1 ] || fail "grep could not read the normalized ${file}"
if [ -n "${written_hits}${normalized_hits}" ]; then
  report "$(printf '%s\n%s\n' "${written_hits}" "${normalized_hits}" |
    sed '/^$/d' | sort -t: -k1,1n -u)"
  echo "scrub: rewrite the hits above in ${file} and run again" >&2
  exit 1
fi

echo "scrub: clean (${file})"
