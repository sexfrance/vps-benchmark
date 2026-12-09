#!/bin/sh
# shellcheck disable=SC3043
# (SC3043: `local` is not POSIX, but bash, dash, busybox ash and mksh all
# support it, and those are the shells this script runs in.)
#
# vps-benchmark: a free, open-source, one-line Linux server benchmark.
# vps-benchmark by VeloRDP - fast VPS and containers in Amsterdam (https://velordp.cloud)
#
#   curl -sL https://velordp.cloud/bench.sh | bash
#   wget -qO- https://velordp.cloud/bench.sh | bash
#   curl -sL https://velordp.cloud/bench.sh | bash -s -- --quick --no-upload
#
# Measures system info, CPU, disk and network, prints a summary and, unless
# you pass --no-upload, uploads the numbers to get a share link. It installs
# nothing, writes only to temporary files that it removes when it ends, and
# runs as root or as a normal user. Plain POSIX sh: bash, dash and busybox ash
# all run it.
#
# How each test works, and what the upload contains: README.md, or
# https://github.com/sexfrance/vps-benchmark
#
# MIT licence. Copyright (c) VeloRDP.

LC_ALL=C
export LC_ALL

VERSION="1.0.0"
# Version of the JSON result. The server reads it to know the shape.
SCHEMA=1
SITE_URL="https://velordp.cloud"
# Where results are uploaded. Overridable for testing against a local copy
# of the site; the default is the only place a result is ever sent.
API_URL="${VPS_BENCHMARK_API:-$SITE_URL/api/bench}"
REPO_URL="https://github.com/sexfrance/vps-benchmark"

# ---------------------------------------------------------------------------
# Network test targets
# ---------------------------------------------------------------------------
# Downloads: id|provider|location|region|url|in --quick
# Public test files that their owners publish for exactly this. Each one is
# downloaded once over one HTTPS connection, for at most DL_SECS seconds, and
# only the first 100 MB at most (the files are 100 MB or smaller).
DL_TARGETS='velordp-ams|VeloRDP|Amsterdam, NL|EU|https://ping.velordp.cloud:8443/lg/100mb.bin|1
cloudflare|Cloudflare|Nearest edge|ANY|https://speed.cloudflare.com/__down?bytes=50000000|1
hetzner-nbg|Hetzner|Nuremberg, DE|EU|https://nbg1-speed.hetzner.com/100MB.bin|0
ovh-fr|OVH|France|EU|https://proof.ovh.net/files/100Mb.dat|0
vultr-lon|Vultr|London, UK|EU|https://lon-gb-ping.vultr.com/vultr.com.100MB.bin|0
hetzner-ash|Hetzner|Ashburn, US|NA|https://ash-speed.hetzner.com/100MB.bin|1
vultr-lax|Vultr|Los Angeles, US|NA|https://lax-ca-us-ping.vultr.com/vultr.com.100MB.bin|0
vultr-sgp|Vultr|Singapore, SG|AS|https://sgp-ping.vultr.com/vultr.com.100MB.bin|1
vultr-hnd|Vultr|Tokyo, JP|AS|https://hnd-jp-ping.vultr.com/vultr.com.100MB.bin|0
vultr-syd|Vultr|Sydney, AU|OC|https://syd-au-ping.vultr.com/vultr.com.100MB.bin|0'

# Latency: id|name|location|url
# Only the TCP handshake is timed (one round trip); the HTTP answer is ignored.
LAT_TARGETS='cloudflare-dns|Cloudflare DNS|Anycast|https://one.one.one.one/
google-dns|Google DNS|Anycast|https://dns.google/
quad9-dns|Quad9 DNS|Anycast|https://dns.quad9.net/
velordp-ams|VeloRDP|Amsterdam, NL|https://ping.velordp.cloud:8443/ping'

# Upload: the nearest Cloudflare edge accepts and discards a POST body.
UP_URL="https://speed.cloudflare.com/__up"

# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------
QUICK=0
RUN_NET=1
RUN_DISK=1
UPLOAD=1
JSON=0
DISK_DIR_OPT=""

usage() {
	cat <<EOF
vps-benchmark $VERSION - a one-line Linux server benchmark by VeloRDP

Usage:
  curl -sL $SITE_URL/bench.sh | bash
  curl -sL $SITE_URL/bench.sh | bash -s -- [options]
  bash vps-benchmark.sh [options]

Options:
  --quick          Shorter tests (about a minute) with fewer network locations
  --no-net         Skip the network tests
  --no-disk        Skip the disk test
  --no-upload      Keep the result on this server: no share link
  --json           Print the result as JSON on stdout (progress goes to stderr)
  --disk-dir DIR   Run the disk test in DIR (default: the current folder,
                   else your home folder, else /var/tmp)
  -h, --help       Show this help
  -v, --version    Show the version

Nothing is installed. Temporary files are removed when the script ends.
Source and documentation: $REPO_URL
EOF
}

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
# Human-readable output goes to stdout, or to stderr with --json, so that
# stdout then carries the JSON document and nothing else.
OUT_TTY=0
C_B=""
C_D=""
C_A=""
C_R=""

setup_output() {
	if [ "$JSON" = 1 ]; then
		[ -t 2 ] && OUT_TTY=1
	else
		[ -t 1 ] && OUT_TTY=1
	fi
	if [ "$OUT_TTY" = 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
		C_B=$(printf '\033[1m')
		C_D=$(printf '\033[2m')
		C_A=$(printf '\033[34m')
		C_R=$(printf '\033[0m')
	fi
}

out() {
	if [ "$JSON" = 1 ]; then printf '%s\n' "$*" >&2; else printf '%s\n' "$*"; fi
}

out_raw() {
	if [ "$JSON" = 1 ]; then printf '%s' "$*" >&2; else printf '%s' "$*"; fi
}

# A table row: printf format, then values.
row() {
	local fmt="$1"
	shift
	# shellcheck disable=SC2059 # the format is ours, the values are arguments
	if [ "$JSON" = 1 ]; then printf "$fmt" "$@" >&2; else printf "$fmt" "$@"; fi
}

heading() {
	out ""
	if [ -n "${2:-}" ]; then
		out "${C_B}$1${C_R}  ${C_D}$2${C_R}"
	else
		out "${C_B}$1${C_R}"
	fi
}

# One line saying what runs now. On a terminal each line replaces the last.
progress() {
	if [ "$OUT_TTY" = 1 ]; then
		out_raw "$(printf '\r\033[K%s  %s%s' "$C_D" "$*" "$C_R")"
	else
		out "  $*"
	fi
}

progress_done() {
	if [ "$OUT_TTY" = 1 ]; then out_raw "$(printf '\r\033[K')"; fi
}

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------
have() { command -v "$1" >/dev/null 2>&1; }

# Milliseconds from an arbitrary start. bash 5 has EPOCHREALTIME; GNU and
# most busybox builds have `date +%s%N`; /proc/uptime (1/100 s) works on
# every Linux.
now_ms() {
	local t
	if [ -n "${EPOCHREALTIME:-}" ]; then
		t=$EPOCHREALTIME
		awk -v t="$t" 'BEGIN { sub(/,/, ".", t); printf "%.0f\n", t * 1000 }'
		return
	fi
	t=$(date +%s%N 2>/dev/null)
	case $t in
	'' | *[!0-9]*) ;;
	*)
		if [ "${#t}" -gt 12 ]; then
			echo "${t%??????}"
			return
		fi
		;;
	esac
	awk '{ printf "%.0f\n", $1 * 1000 }' /proc/uptime
}

# A JSON string, or null when empty. Printable ASCII only, no < or >, cut to
# $2 characters, quotes and backslashes escaped.
json_str() {
	local s
	s=$(printf '%s' "$1" | tr -cd ' -~' | tr -d '<>' | cut -c "1-${2:-80}" | sed 's/^ *//; s/ *$//')
	if [ -z "$s" ]; then
		printf 'null'
		return
	fi
	printf '"%s"' "$(printf '%s' "$s" | sed 's/\\/\\\\/g; s/"/\\"/g')"
}

# A JSON number, or null when the value is empty or not a plain number.
json_num() {
	case $1 in
	'' | *[!0-9.]* | .* | *.*.*) printf 'null' ;;
	*) printf '%s' "$1" ;;
	esac
}

json_bool() {
	case $1 in
	true | false) printf '%s' "$1" ;;
	*) printf 'null' ;;
	esac
}

# Number with $2 decimals (default 1), or "-" when empty.
fmt_dec() {
	if [ -z "$1" ]; then
		printf -- '-'
		return
	fi
	awk -v n="$1" -v d="${2:-1}" 'BEGIN { f = "%." d "f"; printf f, n }'
}

# 51234 -> 51.2k
fmt_k() {
	if [ -z "$1" ]; then
		printf -- '-'
		return
	fi
	awk -v n="$1" 'BEGIN { if (n >= 1000000) printf "%.2fM", n / 1000000; else if (n >= 1000) printf "%.1fk", n / 1000; else printf "%d", n }'
}

# Mbit/s, with Gbit/s from 1000 up.
fmt_mbps() {
	if [ -z "$1" ]; then
		printf 'unavailable'
		return
	fi
	awk -v n="$1" 'BEGIN { if (n >= 1000) printf "%.2f Gbit/s", n / 1000; else printf "%.1f Mbit/s", n }'
}

# MiB -> "7.8 GiB" / "512 MiB"
fmt_mib() {
	if [ -z "$1" ]; then
		printf -- '-'
		return
	fi
	awk -v n="$1" 'BEGIN { if (n >= 1024) printf "%.1f GiB", n / 1024; else printf "%d MiB", n }'
}

# Median of the numbers on stdin, one per line. Empty when there are none.
median() {
	sort -n | awk '{ a[NR] = $1 } END { if (NR == 0) exit; if (NR % 2) print a[(NR + 1) / 2]; else print (a[NR / 2] + a[NR / 2 + 1]) / 2 }'
}

NOTES=""
note() {
	case " $NOTES " in
	*" $1 "*) ;;
	*) NOTES="${NOTES:+$NOTES }$1" ;;
	esac
}

# ---------------------------------------------------------------------------
# Clean-up: every temporary file goes, however the script ends.
# ---------------------------------------------------------------------------
TMP_DIR=""
DISK_WORK=""
BG_PIDS=""
UPLOADING=0

cleanup() {
	if [ -n "$BG_PIDS" ]; then
		# shellcheck disable=SC2086 # a list of process ids
		kill $BG_PIDS 2>/dev/null
		BG_PIDS=""
	fi
	if [ -n "$DISK_WORK" ]; then
		rm -rf "$DISK_WORK" 2>/dev/null
		DISK_WORK=""
	fi
	if [ -n "$TMP_DIR" ]; then
		rm -rf "$TMP_DIR" 2>/dev/null
		TMP_DIR=""
	fi
}

on_interrupt() {
	progress_done
	cleanup
	out ""
	if [ "$UPLOADING" = 1 ]; then
		out "Stopped. Nothing was uploaded; your results are above. Temporary files are removed."
	elif [ "$UPLOADING" = 2 ]; then
		out "Stopped while uploading, so the result may or may not have reached the server."
		out "Your results are above. Temporary files are removed."
	else
		out "Stopped. Temporary files are removed and nothing was uploaded."
	fi
	exit 130
}

# ---------------------------------------------------------------------------
# System information
# ---------------------------------------------------------------------------
SYS_OS=""
SYS_KERNEL=""
SYS_ARCH=""
SYS_VIRT=""
CPU_MODEL=""
CPU_CORES=""
CPU_MHZ=""
CPU_AES=""
CPU_VMX=""
RAM_MB=""
SWAP_MB=""
DISK_GB=""
HAS_V4=""
HAS_V6=""

detect_virt() {
	local v="" vendor="" product=""
	if have systemd-detect-virt; then
		v=$(systemd-detect-virt 2>/dev/null)
	fi
	if [ -z "$v" ] || [ "$v" = none ]; then
		v=""
		# Containers first: they share the host kernel, so CPU flags say nothing.
		if [ -e /proc/vz ] && [ ! -e /proc/bc ]; then
			v=openvz
		elif [ -f /.dockerenv ]; then
			v=docker
		elif [ -f /run/.containerenv ]; then
			v=podman
		elif [ -r /run/systemd/container ]; then
			v=$(head -n 1 /run/systemd/container 2>/dev/null)
		elif [ -e /dev/.lxc-boot-id ] || grep -qa 'container=lxc' /proc/1/environ 2>/dev/null || grep -q lxcfs /proc/mounts 2>/dev/null; then
			v=lxc
		elif grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
			v=wsl
		fi
	fi
	if [ -z "$v" ]; then
		vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)
		product=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
		case "$vendor $product" in
		*QEMU* | *KVM* | *Bochs*) v=kvm ;;
		*VMware*) v=vmware ;;
		*Microsoft*) v=microsoft ;;
		*VirtualBox* | *innotek*) v=oracle ;;
		*Xen*) v=xen ;;
		*Amazon*) v=amazon ;;
		*Google*) v=google ;;
		*Parallels*) v=parallels ;;
		esac
	fi
	if [ -z "$v" ] && [ -d /proc/xen ]; then v=xen; fi
	if [ -z "$v" ]; then
		if grep -qw hypervisor /proc/cpuinfo 2>/dev/null; then v=vm; else v=none; fi
	fi
	printf '%s' "$v" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c 1-24
}

collect_system() {
	local f kb
	if [ -r /etc/os-release ]; then
		SYS_OS=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release | head -n 1 | tr -d '"')
		[ -n "$SYS_OS" ] || SYS_OS=$(sed -n 's/^NAME=//p' /etc/os-release | head -n 1 | tr -d '"')
	fi
	[ -n "$SYS_OS" ] || SYS_OS=$(uname -s 2>/dev/null)
	SYS_KERNEL=$(uname -r 2>/dev/null)
	SYS_ARCH=$(uname -m 2>/dev/null)

	f=/proc/cpuinfo
	CPU_MODEL=$(awk -F: '/^model name/ { sub(/^[ \t]+/, "", $2); print $2; exit }' "$f" 2>/dev/null)
	if [ -z "$CPU_MODEL" ] && have lscpu; then
		CPU_MODEL=$(lscpu 2>/dev/null | awk -F: '/^Model name/ { sub(/^[ \t]+/, "", $2); print $2; exit }')
	fi
	if [ -z "$CPU_MODEL" ]; then
		CPU_MODEL=$(awk -F: '/^(Hardware|cpu model|Processor)/ { sub(/^[ \t]+/, "", $2); print $2; exit }' "$f" 2>/dev/null)
	fi
	CPU_MODEL=$(printf '%s' "$CPU_MODEL" | tr -s ' \t' '  ')
	[ -n "$CPU_MODEL" ] || CPU_MODEL="Unknown CPU"

	CPU_CORES=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || grep -c '^processor' "$f" 2>/dev/null)
	case $CPU_CORES in '' | *[!0-9]* | 0) CPU_CORES=1 ;; esac

	CPU_MHZ=$(awk -F: '/^cpu MHz/ { gsub(/ /, "", $2); printf "%.0f", $2; exit }' "$f" 2>/dev/null)
	if [ -z "$CPU_MHZ" ] && have lscpu; then
		CPU_MHZ=$(lscpu 2>/dev/null | awk -F: '/^CPU max MHz/ { gsub(/ /, "", $2); printf "%.0f", $2; exit }')
	fi
	case $CPU_MHZ in '' | *[!0-9]* | 0) CPU_MHZ="" ;; esac

	if grep -qw aes "$f" 2>/dev/null; then CPU_AES=true; else CPU_AES=false; fi
	if grep -qwE 'vmx|svm' "$f" 2>/dev/null; then CPU_VMX=true; else CPU_VMX=false; fi

	RAM_MB=$(awk '/^MemTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo 2>/dev/null)
	SWAP_MB=$(awk '/^SwapTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo 2>/dev/null)

	kb=$(df -Pk / 2>/dev/null | awk 'NR == 2 { print $2 }')
	case $kb in '' | *[!0-9]*) DISK_GB="" ;; *) DISK_GB=$(awk -v k="$kb" 'BEGIN { printf "%.1f", k / 1048576 }') ;; esac

	SYS_VIRT=$(detect_virt)
}

virt_label() {
	case $1 in
	none) printf 'None detected (dedicated)' ;;
	kvm | qemu) printf 'KVM' ;;
	lxc | lxc-libvirt) printf 'LXC container' ;;
	openvz) printf 'OpenVZ container' ;;
	docker) printf 'Docker container' ;;
	podman) printf 'Podman container' ;;
	vmware) printf 'VMware' ;;
	microsoft) printf 'Hyper-V' ;;
	wsl) printf 'WSL' ;;
	xen) printf 'Xen' ;;
	oracle) printf 'VirtualBox' ;;
	amazon) printf 'AWS (Nitro / Xen)' ;;
	google) printf 'Google Cloud (KVM)' ;;
	vm) printf 'Virtual machine' ;;
	*) printf '%s' "$1" ;;
	esac
}

# ---------------------------------------------------------------------------
# CPU
# ---------------------------------------------------------------------------
# sysbench when it is installed: `sysbench cpu --cpu-max-prime=10000`, one
# thread and then one per core, events per second.
#
# Otherwise the built-in test runs the same algorithm in awk: for every
# number from 3 to 10000, trial division up to its square root. One event is
# one full pass. The number of events is calibrated to fill CPU_SECS, then
# timed; the score is events per second. Interpreted awk is far slower than
# sysbench's C, so the two scales are different, and gawk, mawk and busybox
# awk differ from each other too: the method is recorded with the score.
CPU_METHOD=""
CPU_SINGLE=""
CPU_MULTI=""
CPU_SECS=5

CPU_AWK='BEGIN {
	c = 0
	for (e = 0; e < events; e++) {
		for (x = 3; x <= 10000; x++) {
			t = sqrt(x)
			for (l = 2; l <= t; l++) if (x % l == 0) break
			if (l > t) c++
		}
	}
	print c
}'

awk_flavor() {
	local v
	# busybox prints its banner after an error line, so look at a few lines.
	v=$(awk --version 2>&1 | head -n 5)
	case $v in
	*mawk*) echo mawk ;;
	*BusyBox* | *busybox*) echo busybox ;;
	*GNU*) echo gawk ;;
	*)
		v=$(awk -W version 2>&1 | head -n 1)
		case $v in
		*mawk*) echo mawk ;;
		*) echo other ;;
		esac
		;;
	esac
}

sysbench_eps() {
	sysbench cpu --cpu-max-prime=10000 --threads="$1" --time="$CPU_SECS" run 2>/dev/null |
		awk -F: '/events per second/ { gsub(/[ \t]/, "", $2); print $2; exit }'
}

cpu_test() {
	local k el t0 t1 n i pids
	if have sysbench; then
		progress "CPU: sysbench, 1 thread"
		CPU_SINGLE=$(sysbench_eps 1)
		if [ -n "$CPU_SINGLE" ]; then
			progress "CPU: sysbench, $CPU_CORES threads"
			CPU_MULTI=$(sysbench_eps "$CPU_CORES")
			CPU_METHOD=sysbench
			CPU_SINGLE=$(fmt_dec "$CPU_SINGLE" 1)
			[ -n "$CPU_MULTI" ] && CPU_MULTI=$(fmt_dec "$CPU_MULTI" 1)
			progress_done
			return
		fi
		# sysbench 0.4 prints no events per second: use the built-in test.
	fi
	note sysbench-missing
	CPU_METHOD="awk-$(awk_flavor)"

	progress "CPU: built-in test, calibrating"
	k=1
	while :; do
		t0=$(now_ms)
		awk -v events="$k" "$CPU_AWK" >/dev/null
		t1=$(now_ms)
		el=$((t1 - t0))
		if [ "$el" -ge 400 ] || [ "$k" -ge 1000000 ]; then break; fi
		k=$((k * 4))
	done
	n=$(awk -v k="$k" -v el="$el" -v s="$CPU_SECS" 'BEGIN { if (el < 1) el = 1; n = int(k * s * 1000 / el); if (n < 1) n = 1; print n }')

	progress "CPU: built-in test, 1 core"
	t0=$(now_ms)
	awk -v events="$n" "$CPU_AWK" >/dev/null
	t1=$(now_ms)
	el=$((t1 - t0))
	CPU_SINGLE=$(awk -v n="$n" -v el="$el" 'BEGIN { if (el < 1) el = 1; printf "%.1f", n * 1000 / el }')

	progress "CPU: built-in test, $CPU_CORES cores"
	pids=""
	i=0
	t0=$(now_ms)
	while [ "$i" -lt "$CPU_CORES" ]; do
		awk -v events="$n" "$CPU_AWK" >/dev/null &
		pids="$pids $!"
		i=$((i + 1))
	done
	BG_PIDS=$pids
	# shellcheck disable=SC2086 # a list of process ids
	wait $pids
	BG_PIDS=""
	t1=$(now_ms)
	el=$((t1 - t0))
	CPU_MULTI=$(awk -v n="$n" -v c="$CPU_CORES" -v el="$el" 'BEGIN { if (el < 1) el = 1; printf "%.1f", n * c * 1000 / el }')
	progress_done
}

# ---------------------------------------------------------------------------
# Disk
# ---------------------------------------------------------------------------
# fio when installed: random 50/50 read/write at 4k, 64k, 512k and 1m, queue
# depth 64, 2 jobs, direct I/O, on a test file in DISK_DIR. Otherwise a
# sequential dd write and read of the same file size.
DISK_METHOD=""
DISK_DIR=""
DISK_FS=""
DISK_SIZE_MB=""
FIO_ENGINE=""
FIO_DIRECT=""
FIO_SECS=8
FIO_SIZE_MB=1024
DD_WRITE=""
DD_READ=""

# Filesystem type of an absolute path, from the longest matching mount point.
fs_type() {
	awk -v d="$1/" '{
		mp = $2; gsub(/\\040/, " ", mp)
		m = (mp == "/") ? "/" : mp "/"
		if (index(d, m) == 1 && length(m) >= best) { best = length(m); t = $3 }
	} END { print t }' /proc/mounts 2>/dev/null
}

pick_disk_dir() {
	local d abs t
	for d in "$DISK_DIR_OPT" "$(pwd 2>/dev/null)" "${HOME:-}" /var/tmp /tmp; do
		if [ -z "$d" ] || [ ! -d "$d" ] || [ ! -w "$d" ]; then continue; fi
		abs=$(cd "$d" 2>/dev/null && pwd -P) || continue
		t=$(fs_type "$abs")
		# A RAM-backed folder would measure memory, not the disk. An explicit
		# --disk-dir is used as given.
		if [ "$d" != "$DISK_DIR_OPT" ]; then
			case $t in tmpfs | ramfs | devtmpfs | proc | sysfs) continue ;; esac
		fi
		DISK_DIR=$abs
		DISK_FS=$t
		return 0
	done
	return 1
}

# Reads fio's JSON on stdin; prints "read_iops write_iops read_kib_s write_kib_s".
fio_parse() {
	awk '
		/"read" *: *\{/ { sec = "r"; next }
		/"write" *: *\{/ { sec = "w"; next }
		/"trim" *: *\{/ || /"sync" *: *\{/ { sec = ""; next }
		sec != "" && /"bw" *:/ { v = $0; sub(/.*: */, "", v); sub(/[ ,].*/, "", v); if (!((sec "bw") in got)) got[sec "bw"] = v }
		sec != "" && /"iops" *:/ { v = $0; sub(/.*: */, "", v); sub(/[ ,].*/, "", v); if (!((sec "iops") in got)) got[sec "iops"] = v }
		END { printf "%.0f %.0f %.0f %.0f\n", got["riops"], got["wiops"], got["rbw"], got["wbw"] }'
}

# fio_run engine direct block_size seconds ramp_seconds size_mb
fio_run() {
	fio --name=vps-benchmark --filename="$DISK_WORK/test.fio" --size="${6}m" \
		--ioengine="$1" --direct="$2" --rw=randrw --rwmixread=50 --bs="$3" \
		--iodepth=64 --numjobs=2 --group_reporting --runtime="$4" --time_based \
		--ramp_time="$5" --gtod_reduce=1 --norandommap --randrepeat=0 \
		--output-format=json 2>/dev/null | fio_parse
}

disk_test() {
	local free_mb need r engine direct bs res riops wiops rkb wkb t0 t1 el size
	if ! pick_disk_dir; then
		note disk-no-folder
		return
	fi
	DISK_WORK=$(mktemp -d "$DISK_DIR/.vps-benchmark.XXXXXX" 2>/dev/null) || {
		DISK_WORK=""
		note disk-no-folder
		return
	}

	# Leave at least 256 MiB free on the disk being tested.
	free_mb=$(df -Pk "$DISK_DIR" 2>/dev/null | awk 'NR == 2 { printf "%d", $4 / 1024 }')
	case $free_mb in '' | *[!0-9]*) free_mb=0 ;; esac
	size=$FIO_SIZE_MB
	need=$((size + 256))
	if [ "$free_mb" -lt "$need" ]; then
		size=$(((free_mb - 256) / 2))
		if [ "$size" -lt 128 ]; then
			note disk-low-space
			return
		fi
		note disk-small-file
	fi
	DISK_SIZE_MB=$size

	if have fio; then
		# Find a setup this system accepts: an async engine with direct I/O
		# first, page-cache I/O only when the filesystem refuses direct I/O.
		progress "Disk: checking how fio can run here"
		for r in "libaio 1" "io_uring 1" "posixaio 1" "psync 1" "libaio 0" "psync 0"; do
			engine=${r% *}
			direct=${r#* }
			res=$(fio_run "$engine" "$direct" 4k 1 0 64)
			riops=${res%% *}
			case $res in "0 0 "* | "") continue ;; esac
			[ -n "$riops" ] || continue
			FIO_ENGINE=$engine
			FIO_DIRECT=$direct
			break
		done
		if [ -n "$FIO_ENGINE" ]; then
			DISK_METHOD="fio"
			[ "$FIO_DIRECT" = 0 ] && note disk-no-direct
			: >"$TMP_DIR/fio.txt"
			for bs in 4k 64k 512k 1m; do
				progress "Disk: fio random read/write, $bs blocks"
				res=$(fio_run "$FIO_ENGINE" "$FIO_DIRECT" "$bs" "$FIO_SECS" 1 "$size")
				# shellcheck disable=SC2086 # split the numbers into fields
				set -- $res
				riops=${1:-0}
				wiops=${2:-0}
				rkb=${3:-0}
				wkb=${4:-0}
				printf '%s|%s|%s|%s|%s\n' "$bs" "$riops" "$wiops" "$rkb" "$wkb" >>"$TMP_DIR/fio.txt"
			done
			rm -f "$DISK_WORK/test.fio"
			progress_done
			return
		fi
		note fio-failed
	else
		note fio-missing
	fi

	# dd fallback: sequential write with an fsync at the end, then a read.
	DISK_METHOD="dd"
	progress "Disk: dd sequential write, $size MiB"
	t0=$(now_ms)
	if dd if=/dev/zero of="$DISK_WORK/test.dd" bs=1048576 count="$size" conv=fsync 2>/dev/null; then
		t1=$(now_ms)
		el=$((t1 - t0))
		DD_WRITE=$(awk -v s="$size" -v el="$el" 'BEGIN { if (el < 1) el = 1; printf "%.1f", s * 1048576 / 1000000 / (el / 1000) }')
		progress "Disk: dd sequential read, $size MiB"
		# Read past the page cache: direct I/O, or as root drop the cache first.
		t0=$(now_ms)
		if dd if="$DISK_WORK/test.dd" of=/dev/null bs=1048576 iflag=direct 2>/dev/null; then
			t1=$(now_ms)
		elif [ "$(id -u)" = 0 ] && sync && (echo 3 >/proc/sys/vm/drop_caches) 2>/dev/null; then
			t0=$(now_ms)
			dd if="$DISK_WORK/test.dd" of=/dev/null bs=1048576 2>/dev/null
			t1=$(now_ms)
		else
			t1=""
			note dd-read-skipped
		fi
		if [ -n "$t1" ]; then
			el=$((t1 - t0))
			DD_READ=$(awk -v s="$size" -v el="$el" 'BEGIN { if (el < 1) el = 1; printf "%.1f", s * 1048576 / 1000000 / (el / 1000) }')
		fi
	else
		DISK_METHOD=""
		note disk-write-failed
	fi
	rm -f "$DISK_WORK/test.dd"
	progress_done
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
NET_IP=""
DL_SECS=6
UP_SECS=8
UP_BYTES=25000000
LAT_TRIES=5

net_check() {
	local url
	for url in "https://one.one.one.one/cdn-cgi/trace" "https://ping.velordp.cloud:8443/ping"; do
		if [ "$HAS_V4" != true ] && curl -4 -s -o /dev/null --connect-timeout 4 --max-time 6 "$url" 2>/dev/null; then HAS_V4=true; fi
		if [ "$HAS_V6" != true ] && curl -6 -s -o /dev/null --connect-timeout 4 --max-time 6 "$url" 2>/dev/null; then HAS_V6=true; fi
	done
	[ "$HAS_V4" = true ] || HAS_V4=false
	[ "$HAS_V6" = true ] || HAS_V6=false
}

net_test() {
	local fam id prov loc region url quick res code size tn tc ts tt mbps rtt name i samples lost ms
	fam="-$NET_IP"

	# Latency: TCP connect time minus DNS time, LAT_TRIES tries, the median.
	: >"$TMP_DIR/lat.txt"
	printf '%s\n' "$LAT_TARGETS" | while IFS='|' read -r id name loc url; do
		[ -n "$id" ] || continue
		progress "Network: latency to $name ($loc)"
		samples=""
		lost=0
		i=0
		while [ "$i" -lt "$LAT_TRIES" ]; do
			res=$(curl "$fam" -s -o /dev/null -I --connect-timeout 3 --max-time 4 \
				-w '%{time_namelookup} %{time_connect}' "$url" 2>/dev/null)
			ms=$(printf '%s' "$res" | awk '{ if ($2 > 0) printf "%.2f", ($2 - $1) * 1000 }')
			if [ -n "$ms" ]; then samples="$samples$ms
"; else lost=$((lost + 1)); fi
			i=$((i + 1))
		done
		ms=$(printf '%s' "$samples" | grep . | median)
		[ -n "$ms" ] && ms=$(fmt_dec "$ms" 1)
		printf '%s|%s|%s|%s|%s\n' "$id" "$name" "$loc" "$ms" "$lost" >>"$TMP_DIR/lat.txt"
	done

	# Downloads: one HTTPS stream each, timed from the first byte to the last,
	# so connection set-up does not count as transfer time.
	: >"$TMP_DIR/dl.txt"
	printf '%s\n' "$DL_TARGETS" | while IFS='|' read -r id prov loc region url quick; do
		[ -n "$id" ] || continue
		[ "$QUICK" = 1 ] && [ "$quick" != 1 ] && continue
		progress "Network: download from $prov, $loc"
		res=$(curl "$fam" -s -L -o /dev/null --connect-timeout 5 --max-time "$DL_SECS" \
			-H 'Cache-Control: no-cache' \
			-w '%{http_code} %{size_download} %{time_namelookup} %{time_connect} %{time_starttransfer} %{time_total}' \
			"$url" 2>/dev/null)
		# shellcheck disable=SC2086 # split the numbers into fields
		set -- $res
		code=${1:-000}
		size=${2:-0}
		tn=${3:-0}
		tc=${4:-0}
		ts=${5:-0}
		tt=${6:-0}
		mbps=""
		rtt=""
		case $code in
		2*)
			mbps=$(awk -v s="$size" -v ts="$ts" -v tt="$tt" 'BEGIN {
				if (s < 1000000) exit
				d = tt - ts; if (d < 0.05) d = tt
				if (d <= 0) exit
				printf "%.1f", s * 8 / d / 1000000 }')
			;;
		esac
		rtt=$(awk -v a="$tn" -v b="$tc" 'BEGIN { if (b > 0 && b >= a) printf "%.1f", (b - a) * 1000 }')
		printf '%s|%s|%s|%s|%s|%s\n' "$id" "$prov" "$loc" "$region" "$mbps" "$rtt" >>"$TMP_DIR/dl.txt"
	done

	# Upload: a POST of UP_BYTES zero bytes to the nearest Cloudflare edge.
	: >"$TMP_DIR/up.txt"
	progress "Network: upload to Cloudflare (nearest edge)"
	res=$(head -c "$UP_BYTES" /dev/zero | curl "$fam" -s -o /dev/null --connect-timeout 5 --max-time "$UP_SECS" \
		-H 'Content-Type: application/octet-stream' --data-binary @- \
		-w '%{http_code} %{size_upload} %{time_pretransfer} %{time_total}' "$UP_URL" 2>/dev/null)
	# shellcheck disable=SC2086 # split the numbers into fields
	set -- $res
	mbps=$(awk -v c="${1:-000}" -v s="${2:-0}" -v tp="${3:-0}" -v tt="${4:-0}" 'BEGIN {
		if (s < 1000000 || c !~ /^2/) exit
		d = tt - tp; if (d < 0.05) d = tt
		if (d <= 0) exit
		printf "%.1f", s * 8 / d / 1000000 }')
	printf '%s|%s|%s|%s\n' cloudflare Cloudflare "Nearest edge" "$mbps" >>"$TMP_DIR/up.txt"
	progress_done
}

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
yes_no() {
	case $1 in
	true) printf 'yes' ;;
	false) printf 'no' ;;
	*) printf -- '-' ;;
	esac
}

print_summary() {
	local swap disk bs riops wiops rkb wkb id prov loc region mbps rtt name ms lost

	heading "System"
	row '  %-16s %s\n' "OS" "$SYS_OS"
	row '  %-16s %s (%s)\n' "Kernel" "$SYS_KERNEL" "$SYS_ARCH"
	row '  %-16s %s\n' "CPU" "$CPU_MODEL"
	if [ -n "$CPU_MHZ" ]; then
		row '  %-16s %s @ %s MHz  (AES-NI %s, VM-x/AMD-V %s)\n' "Cores" "$CPU_CORES" "$CPU_MHZ" "$(yes_no "$CPU_AES")" "$(yes_no "$CPU_VMX")"
	else
		row '  %-16s %s  (AES-NI %s, VM-x/AMD-V %s)\n' "Cores" "$CPU_CORES" "$(yes_no "$CPU_AES")" "$(yes_no "$CPU_VMX")"
	fi
	swap="no swap"
	[ -n "$SWAP_MB" ] && [ "$SWAP_MB" != 0 ] && swap="swap $(fmt_mib "$SWAP_MB")"
	row '  %-16s %s  (%s)\n' "RAM" "$(fmt_mib "$RAM_MB")" "$swap"
	disk="-"
	[ -n "$DISK_GB" ] && disk="$DISK_GB GiB on /"
	row '  %-16s %s\n' "Disk" "$disk"
	row '  %-16s %s\n' "Virtualization" "$(virt_label "$SYS_VIRT")"
	row '  %-16s %s / %s\n' "IPv4 / IPv6" "$(yes_no "$HAS_V4")" "$(yes_no "$HAS_V6")"

	if [ -n "$CPU_METHOD" ]; then
		if [ "$CPU_METHOD" = sysbench ]; then
			heading "CPU" "sysbench cpu, primes up to 10000, events per second (higher is better)"
		else
			heading "CPU" "built-in awk test (${CPU_METHOD#awk-}), primes up to 10000, events per second"
		fi
		row '  %-16s %s\n' "1 core" "$(fmt_dec "$CPU_SINGLE" 1)"
		row '  %-16s %s\n' "$CPU_CORES cores" "$(fmt_dec "$CPU_MULTI" 1)"
		if [ "$CPU_METHOD" != sysbench ]; then
			out "  ${C_D}Install sysbench for scores you can compare with other sysbench results.${C_R}"
		fi
	fi

	if [ "$DISK_METHOD" = fio ]; then
		heading "Disk" "fio, random 50/50 read/write, $DISK_SIZE_MB MiB file, ${DISK_FS:-?} in $DISK_DIR"
		row '  %-7s %11s %11s %11s %11s %11s\n' "Block" "Read IOPS" "Write IOPS" "Read MB/s" "Write MB/s" "Total MB/s"
		while IFS='|' read -r bs riops wiops rkb wkb; do
			row '  %-7s %11s %11s %11s %11s %11s\n' "$bs" "$(fmt_k "$riops")" "$(fmt_k "$wiops")" \
				"$(awk -v k="$rkb" 'BEGIN { printf "%.1f", k * 1024 / 1000000 }')" \
				"$(awk -v k="$wkb" 'BEGIN { printf "%.1f", k * 1024 / 1000000 }')" \
				"$(awk -v a="$rkb" -v b="$wkb" 'BEGIN { printf "%.1f", (a + b) * 1024 / 1000000 }')"
		done <"$TMP_DIR/fio.txt"
		[ "$FIO_DIRECT" = 0 ] && out "  ${C_D}Direct I/O was refused here, so the page cache may have raised these numbers.${C_R}"
	elif [ "$DISK_METHOD" = dd ]; then
		heading "Disk" "dd, sequential, $DISK_SIZE_MB MiB, ${DISK_FS:-?} in $DISK_DIR"
		row '  %-16s %s\n' "Write" "$(fmt_dec "$DD_WRITE" 1) MB/s"
		if [ -n "$DD_READ" ]; then
			row '  %-16s %s\n' "Read" "$(fmt_dec "$DD_READ" 1) MB/s"
		else
			row '  %-16s %s\n' "Read" "skipped (would have measured RAM: run as root, or install fio)"
		fi
		out "  ${C_D}fio is not installed: this is a simple sequential test. For random IOPS,${C_R}"
		out "  ${C_D}install fio (apt install fio / dnf install fio / apk add fio) and run again.${C_R}"
	elif [ "$RUN_DISK" = 1 ]; then
		heading "Disk"
		out "  Skipped: no writable folder on a real disk with enough free space."
	fi

	if [ -n "$NET_IP" ]; then
		heading "Network download" "one HTTPS stream each, IPv$NET_IP (higher is better)"
		row '  %-17s %-11s %15s %10s\n' "Location" "Provider" "Speed" "RTT"
		while IFS='|' read -r id prov loc region mbps rtt; do
			if [ -n "$rtt" ]; then rtt="$rtt ms"; else rtt="-"; fi
			row '  %-17s %-11s %15s %10s\n' "$loc" "$prov" "$(fmt_mbps "$mbps")" "$rtt"
		done <"$TMP_DIR/dl.txt"
		heading "Network upload" "one HTTPS stream to the nearest Cloudflare edge"
		while IFS='|' read -r id prov loc mbps; do
			row '  %-17s %-11s %15s\n' "$loc" "$prov" "$(fmt_mbps "$mbps")"
		done <"$TMP_DIR/up.txt"
		heading "Latency" "TCP connect time, median of $LAT_TRIES (lower is better)"
		while IFS='|' read -r id name loc ms lost; do
			if [ -n "$ms" ]; then ms="$ms ms"; else ms="no answer"; fi
			row '  %-17s %-14s %12s\n' "$name" "$loc" "$ms"
		done <"$TMP_DIR/lat.txt"
	elif [ "$RUN_NET" = 1 ]; then
		heading "Network"
		if have curl; then
			out "  Skipped: no working internet connection was found."
		else
			out "  Skipped: curl is not installed (apt install curl / dnf install curl / apk add curl)."
		fi
	fi
}

# ---------------------------------------------------------------------------
# JSON result
# ---------------------------------------------------------------------------
build_json() {
	local first bs riops wiops rkb wkb id prov loc region mbps rtt name ms lost n cpu disk net notes

	if [ -n "$CPU_METHOD" ]; then
		cpu=$(printf '{"method":"%s","single":%s,"multi":%s,"threads":%s}' \
			"$CPU_METHOD" "$(json_num "$CPU_SINGLE")" "$(json_num "$CPU_MULTI")" "$CPU_CORES")
	else
		cpu=null
	fi

	if [ "$DISK_METHOD" = fio ]; then
		disk=$(printf '{"method":"fio","fs":%s,"size_mb":%s,"engine":%s,"direct":%s,"fio":[' \
			"$(json_str "$DISK_FS" 16)" "$(json_num "$DISK_SIZE_MB")" "$(json_str "$FIO_ENGINE" 16)" \
			"$([ "$FIO_DIRECT" = 1 ] && echo true || echo false)")
		first=1
		while IFS='|' read -r bs riops wiops rkb wkb; do
			[ "$first" = 1 ] || disk="$disk,"
			first=0
			disk="$disk$(printf '{"bs":"%s","read_iops":%s,"write_iops":%s,"read_kbs":%s,"write_kbs":%s}' \
				"$bs" "$(json_num "$riops")" "$(json_num "$wiops")" "$(json_num "$rkb")" "$(json_num "$wkb")")"
		done <"$TMP_DIR/fio.txt"
		disk="$disk]}"
	elif [ "$DISK_METHOD" = dd ]; then
		disk=$(printf '{"method":"dd","fs":%s,"size_mb":%s,"dd":{"write_mbs":%s,"read_mbs":%s}}' \
			"$(json_str "$DISK_FS" 16)" "$(json_num "$DISK_SIZE_MB")" "$(json_num "$DD_WRITE")" "$(json_num "$DD_READ")")
	else
		disk=null
	fi

	if [ -n "$NET_IP" ]; then
		net="{\"ip\":$NET_IP,\"download\":["
		first=1
		while IFS='|' read -r id prov loc region mbps rtt; do
			[ "$first" = 1 ] || net="$net,"
			first=0
			net="$net$(printf '{"id":"%s","name":%s,"location":%s,"region":"%s","mbps":%s,"rtt_ms":%s}' \
				"$id" "$(json_str "$prov" 32)" "$(json_str "$loc" 40)" "$region" "$(json_num "$mbps")" "$(json_num "$rtt")")"
		done <"$TMP_DIR/dl.txt"
		net="$net],\"upload\":["
		first=1
		while IFS='|' read -r id prov loc mbps; do
			[ "$first" = 1 ] || net="$net,"
			first=0
			net="$net$(printf '{"id":"%s","name":%s,"location":%s,"mbps":%s}' \
				"$id" "$(json_str "$prov" 32)" "$(json_str "$loc" 40)" "$(json_num "$mbps")")"
		done <"$TMP_DIR/up.txt"
		net="$net],\"latency\":["
		first=1
		while IFS='|' read -r id name loc ms lost; do
			[ "$first" = 1 ] || net="$net,"
			first=0
			net="$net$(printf '{"id":"%s","name":%s,"location":%s,"ms":%s,"lost":%s}' \
				"$id" "$(json_str "$name" 32)" "$(json_str "$loc" 40)" "$(json_num "$ms")" "$(json_num "$lost")")"
		done <"$TMP_DIR/lat.txt"
		net="$net]}"
	else
		net=null
	fi

	notes=""
	for n in $NOTES; do notes="${notes:+$notes,}\"$n\""; done

	printf '{"schema":%s,"tool":"vps-benchmark","version":"%s","mode":"%s","duration_s":%s,' \
		"$SCHEMA" "$VERSION" "$([ "$QUICK" = 1 ] && echo quick || echo full)" "$DURATION_S"
	printf '"system":{"os":%s,"kernel":%s,"arch":%s,"virt":%s,"cpu_model":%s,"cpu_cores":%s,"cpu_mhz":%s,"aes":%s,"vmx":%s,"ram_mb":%s,"swap_mb":%s,"disk_gb":%s,"ipv4":%s,"ipv6":%s},' \
		"$(json_str "$SYS_OS" 80)" "$(json_str "$SYS_KERNEL" 64)" "$(json_str "$SYS_ARCH" 16)" \
		"$(json_str "$SYS_VIRT" 24)" "$(json_str "$CPU_MODEL" 100)" "$CPU_CORES" "$(json_num "$CPU_MHZ")" \
		"$(json_bool "$CPU_AES")" "$(json_bool "$CPU_VMX")" "$(json_num "$RAM_MB")" "$(json_num "$SWAP_MB")" \
		"$(json_num "$DISK_GB")" "$(json_bool "$HAS_V4")" "$(json_bool "$HAS_V6")"
	printf '"cpu":%s,"disk":%s,"network":%s,"notes":[%s]}\n' "$cpu" "$disk" "$net" "$notes"
}

# ---------------------------------------------------------------------------
# Upload
# ---------------------------------------------------------------------------
json_field() {
	printf '%s' "$1" | sed -n "s/.*\"$2\" *: *\"\\([^\"]*\\)\".*/\\1/p" | head -n 1
}

upload_result() {
	local resp code body url del err i
	heading "Share your result"
	out "  To get a share link, the result goes to $API_URL:"
	out "  the numbers above, the CPU model and core count, RAM, swap and disk size,"
	out "  the virtualization type, OS, kernel and architecture, and the script version."
	out "  Not sent: the hostname, IP addresses, user names, folder paths or serial numbers."
	out "  VeloRDP stores the result and the country your server connects from, not your"
	out "  IP address. The link is unlisted: only people you give it to can open it."
	out "  ${C_D}Next time, add --no-upload to keep the result on this server.${C_R}"

	# 1: counting down, nothing sent yet. 2: sending.
	UPLOADING=1
	if [ "$OUT_TTY" = 1 ]; then
		i=5
		while [ "$i" -gt 0 ]; do
			out_raw "$(printf '\r\033[K  %sSharing in %s s. Press Ctrl+C to keep it private.%s' "$C_D" "$i" "$C_R")"
			sleep 1
			i=$((i - 1))
		done
		progress_done
	fi

	UPLOADING=2
	if have curl; then
		resp=$(curl -s --connect-timeout 10 --max-time 30 -X POST \
			-H 'Content-Type: application/json' -H "User-Agent: vps-benchmark/$VERSION" \
			--data-binary @"$TMP_DIR/result.json" -w '
%{http_code}' "$API_URL" 2>/dev/null)
		code=$(printf '%s' "$resp" | tail -n 1)
		body=$(printf '%s' "$resp" | sed '$d')
	elif have wget; then
		# busybox wget shows no status code: an answer with a link is a success.
		code=000
		if body=$(wget -q -O - --header='Content-Type: application/json' \
			--post-file="$TMP_DIR/result.json" "$API_URL" 2>/dev/null); then
			code=201
		fi
	else
		code=none
		body=""
	fi
	UPLOADING=0

	url=$(json_field "$body" url)
	del=$(json_field "$body" delete_url)
	case $code in
	2*)
		if [ -n "$url" ]; then
			out ""
			out "  ${C_B}Share link:${C_R}  ${C_A}$url${C_R}"
			if [ -n "$del" ]; then
				out "  ${C_D}Delete link (keep it to yourself): $del${C_R}"
			fi
			return
		fi
		;;
	esac
	err=$(json_field "$body" error | tr -cd ' -~' | cut -c 1-200)
	out ""
	case $code in
	none) out "  Not uploaded: neither curl nor wget is installed. Your results above are complete." ;;
	429) out "  Not uploaded: ${err:-too many uploads from this address for now. Try again later.} Your results above are complete." ;;
	4*) out "  Not uploaded: ${err:-the server did not accept this result.} Your results above are complete." ;;
	*) out "  Not uploaded: the server could not be reached. Your results above are complete; try again later." ;;
	esac
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
DURATION_S=0

main() {
	local start end
	while [ $# -gt 0 ]; do
		case $1 in
		--quick | -q) QUICK=1 ;;
		--no-net) RUN_NET=0 ;;
		--no-disk) RUN_DISK=0 ;;
		--no-upload) UPLOAD=0 ;;
		--json) JSON=1 ;;
		--disk-dir)
			shift
			DISK_DIR_OPT=${1:-}
			;;
		--disk-dir=*) DISK_DIR_OPT=${1#*=} ;;
		-h | --help)
			usage
			return 0
			;;
		-v | --version)
			echo "vps-benchmark $VERSION"
			return 0
			;;
		*)
			printf 'Unknown option: %s\n\n' "$1" >&2
			usage >&2
			return 2
			;;
		esac
		shift
	done

	setup_output
	trap cleanup EXIT
	trap on_interrupt INT TERM HUP

	if [ "$(uname -s 2>/dev/null)" != Linux ]; then
		out "vps-benchmark runs on Linux only."
		return 1
	fi
	if [ -n "$DISK_DIR_OPT" ] && { [ ! -d "$DISK_DIR_OPT" ] || [ ! -w "$DISK_DIR_OPT" ]; }; then
		out "The folder given with --disk-dir does not exist or is not writable: $DISK_DIR_OPT"
		return 2
	fi

	if [ "$QUICK" = 1 ]; then
		CPU_SECS=3
		FIO_SECS=3
		FIO_SIZE_MB=256
		DL_SECS=4
		UP_SECS=5
		UP_BYTES=10000000
		LAT_TRIES=3
	fi

	TMP_DIR=$(mktemp -d 2>/dev/null) || TMP_DIR=$(mktemp -d -t vps-benchmark.XXXXXX 2>/dev/null) || {
		out "Could not create a temporary folder. Is /tmp writable?"
		return 1
	}
	start=$(now_ms)

	out "${C_B}vps-benchmark $VERSION${C_R} by VeloRDP - fast VPS and containers in Amsterdam"
	out "${C_D}Free and open source: $REPO_URL${C_R}"
	if [ "$QUICK" = 1 ]; then
		out "${C_D}Quick run: about a minute. Nothing is installed; temporary files are removed at the end.${C_R}"
	else
		out "${C_D}Full run: 2 to 3 minutes (--quick takes about one). Nothing is installed; temporary files are removed at the end.${C_R}"
	fi
	out ""

	progress "Reading system information"
	collect_system
	if [ "$RUN_NET" = 1 ]; then
		if have curl; then
			progress "Checking the internet connection"
			net_check
			if [ "$HAS_V4" = true ]; then
				NET_IP=4
			elif [ "$HAS_V6" = true ]; then
				NET_IP=6
				note ipv6-only
			else
				note no-network
			fi
		else
			note curl-missing
		fi
	fi
	progress_done

	cpu_test
	if [ "$RUN_DISK" = 1 ]; then disk_test; fi
	if [ -n "$NET_IP" ]; then net_test; fi

	end=$(now_ms)
	DURATION_S=$(((end - start) / 1000))

	print_summary
	build_json >"$TMP_DIR/result.json"

	out ""
	out "${C_D}Finished in $((DURATION_S / 60)) min $((DURATION_S % 60)) s.${C_R}"

	if [ "$UPLOAD" = 1 ]; then
		upload_result
	fi

	out ""
	out "vps-benchmark by VeloRDP - fast VPS and containers in Amsterdam: ${C_A}$SITE_URL${C_R}"

	if [ "$JSON" = 1 ]; then
		cat "$TMP_DIR/result.json"
	fi
	return 0
}

# Everything above only defines functions, so a download cut short runs
# nothing. stdin is /dev/null for the run: with `curl ... | bash` the script
# itself arrives on stdin, and no command may read from it.
main "$@" </dev/null
