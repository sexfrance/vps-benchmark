#!/bin/sh
# Smoke test for vps-benchmark, run by CI inside throwaway containers.
#
#   sh tests/smoke.sh [shell] [--net]
#
# shell: the shell that runs the script (sh, bash or dash; default sh).
# --net: also run the network tests. The test then only checks that the JSON
#        is well formed, because public test servers can be slow or busy.
#
# Needs jq. Never uploads anything (--no-upload is always passed).

set -eu

shell=${1:-sh}
net=0
[ "${2:-}" = "--net" ] && net=1

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/vps-benchmark.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

"$shell" "$script" --help >/dev/null || fail "--help"
"$shell" "$script" --version | grep -q '^vps-benchmark [0-9][0-9.]*$' || fail "--version"
if "$shell" "$script" --bogus >/dev/null 2>&1; then fail "an unknown option was accepted"; fi

if [ "$net" = 1 ]; then
	"$shell" "$script" --quick --no-upload --json >result.json 2>log.txt || {
		cat log.txt
		fail "the run exited with an error"
	}
else
	"$shell" "$script" --quick --no-net --no-upload --json >result.json 2>log.txt || {
		cat log.txt
		fail "the run exited with an error"
	}
fi
cat log.txt

jq -e '
	.schema == 1 and .tool == "vps-benchmark" and (.mode == "quick")
	and .system.cpu_cores >= 1
	and (.cpu.single > 0) and (.cpu.multi > 0)
	and (.disk == null or .disk.method == "fio" or .disk.method == "dd")
	and (.notes | type == "array")
' result.json >/dev/null || {
	cat result.json
	fail "the JSON result is not what was expected"
}

if [ "$net" = 1 ]; then
	jq -e '.network == null or (.network.ip == 4 or .network.ip == 6)' result.json >/dev/null || fail "network section"
else
	jq -e '.network == null' result.json >/dev/null || fail "--no-net still ran network tests"
fi

# Nothing may be left behind in the folder the disk test used.
for left in "$work"/.vps-benchmark.* "$work"/vps-benchmark*; do
	if [ -e "$left" ]; then
		ls -la "$work"
		fail "temporary files were left behind: $left"
	fi
done

echo "smoke test passed ($shell$([ "$net" = 1 ] && echo ', with network'))"
