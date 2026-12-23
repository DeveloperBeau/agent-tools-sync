#!/usr/bin/env bash
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/harness.sh"
source "$HERE/../lib/common.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git init -q --bare -b main "$tmp/remote.git"
git clone -q "$tmp/remote.git" "$tmp/source"
git -C "$tmp/source" config user.name ATS
git -C "$tmp/source" config user.email ats@example.invalid
printf 'old\n' >"$tmp/source/version"
git -C "$tmp/source" add version
git -C "$tmp/source" commit -qm initial
git -C "$tmp/source" push -q origin main
git clone -q "$tmp/remote.git" "$tmp/work"

printf 'new\n' >"$tmp/source/version"
git -C "$tmp/source" commit -qam update
git -C "$tmp/source" push -q origin main

updated() {
  ats_check_update "$tmp/work" > "$tmp/output"
  [ "$?" -eq 2 ] || return 1
  ATS_VERSION=9.9.9 ats_check_update "$tmp/work" >> "$tmp/output"
}
single_banner() {
  [ "$(grep -c 'ats v' "$tmp/output")" = 1 ] &&
    grep -q 'ats v9.9.9' "$tmp/output" &&
    grep -q 'updated from origin/main' "$tmp/output" &&
    ! grep -q 'already up to date' "$tmp/output"
}
check "fast-forward update detected" updated
check "restart shows only the new version and update result" single_banner
check "new content present" test "$(cat "$tmp/work/version")" = new
check "current checkout reports ready" ats_check_update "$tmp/work"
version_shown() { [[ "$(ats_check_update "$tmp/work")" == *"ats v$ATS_VERSION"* ]]; }
check "current version shown during update check" version_shown

printf 'local\n' >"$tmp/work/local"
printf 'newer\n' >"$tmp/source/version"
git -C "$tmp/source" commit -qam newer
git -C "$tmp/source" push -q origin main
check "dirty checkout stays unchanged" ats_check_update "$tmp/work"
check "local file retained" test -f "$tmp/work/local"
check "dirty checkout not fast-forwarded" test "$(cat "$tmp/work/version")" = new

report
