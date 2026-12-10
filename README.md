<p align="center"><img src="assets/banner.png" alt="vps-benchmark: One-line VPS &amp; Linux server benchmark" width="100%"></p>

# vps-benchmark

[![CI](https://github.com/sexfrance/vps-benchmark/actions/workflows/ci.yml/badge.svg)](https://github.com/sexfrance/vps-benchmark/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![POSIX sh](https://img.shields.io/badge/shell-POSIX%20sh-informational)

**A free, open-source VPS benchmark and Linux server benchmark in one line.**
vps-benchmark measures the CPU, runs an fio disk benchmark, tests network speed
and latency to locations in Europe, North America and Asia, prints a clean
summary, and gives you a shareable result link for LowEndTalk, Reddit or
Discord. It is a lightweight alternative to YABS and bench.sh, written from
scratch: plain POSIX shell, no installs, done in 2 to 3 minutes.

```sh
curl -sL https://velordp.cloud/bench.sh | bash
```

<p align="center"><img src="assets/demo.png" alt="vps-benchmark example" width="90%"></p>

```sh
wget -qO- https://velordp.cloud/bench.sh | bash
```

On Alpine without bash, end the line with `| sh` instead. Options go after
`bash -s --`, for example:

```sh
curl -sL https://velordp.cloud/bench.sh | bash -s -- --quick --no-upload
```

vps-benchmark by VeloRDP - fast VPS and containers in Amsterdam
([velordp.cloud](https://velordp.cloud)).

## Contents

- [Sample output](#sample-output)
- [What each test does](#what-each-test-does)
- [Options](#options)
- [Privacy: what is sent and stored](#privacy-what-is-sent-and-stored)
- [Requirements](#requirements)
- [Data use and run time](#data-use-and-run-time)
- [JSON output](#json-output)
- [Reading the results](#reading-the-results)
- [Contributing](#contributing)
- [License](#license)

## Sample output

A full run on a desktop under WSL 2, with fio installed (built without libaio,
so it fell back to the `psync` engine) and no sysbench. A VPS shows the same
sections.

```text
vps-benchmark 1.0.0 by VeloRDP - fast VPS and containers in Amsterdam
Free and open source: https://github.com/sexfrance/vps-benchmark
Full run: 2 to 3 minutes (--quick takes about one). Nothing is installed; temporary files are removed at the end.

System
  OS               Ubuntu 24.04.3 LTS
  Kernel           6.6.87.2-microsoft-standard-WSL2 (x86_64)
  CPU              11th Gen Intel(R) Core(TM) i7-11700 @ 2.50GHz
  Cores            16 @ 2496 MHz  (AES-NI yes, VM-x/AMD-V yes)
  RAM              7.8 GiB  (swap 8.0 GiB)
  Disk             1006.9 GiB on /
  Virtualization   WSL
  IPv4 / IPv6      yes / no

CPU  built-in awk test (gawk), primes up to 10000, events per second
  1 core           63.5
  16 cores         346.1
  Install sysbench for scores you can compare with other sysbench results.

Disk  fio, random 50/50 read/write, 1024 MiB file, ext4 in /home/user
  Block     Read IOPS  Write IOPS   Read MB/s  Write MB/s  Total MB/s
  4k             4.0k        4.0k        16.3        16.5        32.8
  64k             817         839        53.5        55.0       108.5
  512k            224         219       117.3       114.6       231.9
  1m              130         130       136.5       136.1       272.6

Network download  one HTTPS stream each, IPv4 (higher is better)
  Location          Provider              Speed        RTT
  Amsterdam, NL     VeloRDP         87.0 Mbit/s    28.2 ms
  Nearest edge      Cloudflare      35.5 Mbit/s    12.1 ms
  Nuremberg, DE     Hetzner         38.9 Mbit/s    23.3 ms
  France            OVH             87.3 Mbit/s    29.1 ms
  London, UK        Vultr           89.6 Mbit/s    31.4 ms
  Ashburn, US       Hetzner          5.9 Mbit/s   116.4 ms
  Los Angeles, US   Vultr           28.1 Mbit/s   168.8 ms
  Singapore, SG     Vultr            3.1 Mbit/s   186.0 ms
  Tokyo, JP         Vultr            2.4 Mbit/s   240.3 ms
  Sydney, AU        Vultr           17.6 Mbit/s   275.3 ms

Network upload  one HTTPS stream to the nearest Cloudflare edge
  Nearest edge      Cloudflare      92.4 Mbit/s

Latency  TCP connect time, median of 5 (lower is better)
  Cloudflare DNS    Anycast              5.7 ms
  Google DNS        Anycast             20.7 ms
  Quad9 DNS         Anycast             17.2 ms
  VeloRDP           Amsterdam, NL       28.5 ms

Finished in 2 min 12 s.

Share your result
  ...what is sent, then a 5-second pause, then:

  Share link:  https://velordp.cloud/bench/<id>
  Delete link (keep it to yourself): https://velordp.cloud/bench/<id>#delete=<key>

vps-benchmark by VeloRDP - fast VPS and containers in Amsterdam: https://velordp.cloud
```

The desktop's own connection was about 90 Mbit/s, which is why every location
is at or below that.

## What each test does

### System information

Read from `/proc/cpuinfo`, `/proc/meminfo`, `/etc/os-release`, `uname` and
`df`: CPU model, core count (`nproc`, so CPU limits on containers count),
clock speed, AES-NI and VM-x/AMD-V flags, RAM and swap, the size of the root
filesystem, OS, kernel and architecture.

Virtualization comes from `systemd-detect-virt` when it is there. Otherwise
the script looks for container signs (`/proc/vz`, `/.dockerenv`,
`/run/.containerenv`, `/run/systemd/container`, LXC's boot id and lxcfs
mounts, WSL), then the DMI vendor in `/sys/class/dmi/id`, then the
`hypervisor` CPU flag. "None detected" means none of these were found, which
usually means a dedicated server.

IPv4 and IPv6 are each checked with a short HTTPS request.

### CPU

- **With sysbench installed:** `sysbench cpu --cpu-max-prime=10000`, once with
  one thread and once with one thread per core, 5 seconds each (3 with
  `--quick`). The score is events per second, the figure most people quote.
- **Without sysbench:** a built-in test runs the same algorithm in awk: for
  every number from 3 to 10000, trial division up to its square root, and one
  full pass is one event. The script first calibrates how many events fill
  about 5 seconds, then times one process, then one process per core running
  in parallel. The score is events per second.

The built-in scores are on a much lower scale than sysbench's (awk is
interpreted), and gawk, mawk and busybox awk differ from each other, so the
awk flavour is recorded with the score. Compare like with like.

### Disk

- **With fio installed:** random reads and writes mixed 50/50
  (`--rw=randrw --rwmixread=50`) at 4k, 64k, 512k and 1m block sizes, queue
  depth 64, 2 jobs, direct I/O, 8 seconds each after 1 second of warm-up, on a
  1 GiB test file (256 MiB and 3 seconds with `--quick`). The result is read
  and write IOPS and throughput for each block size.
  The script first checks which setup the system accepts, in this order:
  `libaio`, `io_uring`, `posixaio`, `psync` with direct I/O, then `libaio` and
  `psync` without it. The engine and whether direct I/O worked are shown with
  the results: without direct I/O the page cache can raise the numbers.
- **Without fio:** a sequential `dd` write of the same size with an `fsync` at
  the end, then a read with direct I/O (or, as root, after dropping the page
  cache). Otherwise the read is skipped, because it would measure RAM. This is
  a much simpler test: install fio for numbers you can compare.

The test file goes in the current folder, else your home folder, else
`/var/tmp`, never a RAM-backed folder (tmpfs), or wherever `--disk-dir` says.
At least 256 MiB must stay free; on a fuller disk the file is made smaller or
the test is skipped. The file is always removed.

fio does not publish ready-made Linux binaries, so the script never downloads
one: it uses fio when your system has it, and says how to install it when it
does not.

### Network

All network tests use curl and force IPv4 when the server has it (IPv6 only
otherwise).

**Downloads.** One HTTPS download from each location, over a single
connection, for at most 6 seconds (4 with `--quick`). The speed is counted
from the first byte to the last, so connection set-up is not part of it. The
round trip shown next to it is the TCP handshake time of that download.

| Location | Provider | Test file | In `--quick` |
| --- | --- | --- | --- |
| Amsterdam, NL | VeloRDP | `https://ping.velordp.cloud:8443/lg/100mb.bin` | yes |
| Nearest edge | Cloudflare | `https://speed.cloudflare.com/__down?bytes=50000000` | yes |
| Nuremberg, DE | Hetzner | `https://nbg1-speed.hetzner.com/100MB.bin` | |
| France | OVH | `https://proof.ovh.net/files/100Mb.dat` | |
| London, UK | Vultr | `https://lon-gb-ping.vultr.com/vultr.com.100MB.bin` | |
| Ashburn, US | Hetzner | `https://ash-speed.hetzner.com/100MB.bin` | yes |
| Los Angeles, US | Vultr | `https://lax-ca-us-ping.vultr.com/vultr.com.100MB.bin` | |
| Singapore, SG | Vultr | `https://sgp-ping.vultr.com/vultr.com.100MB.bin` | yes |
| Tokyo, JP | Vultr | `https://hnd-jp-ping.vultr.com/vultr.com.100MB.bin` | |
| Sydney, AU | Vultr | `https://syd-au-ping.vultr.com/vultr.com.100MB.bin` | |

These are public files their owners publish for speed tests.

**Upload.** One HTTPS POST of 25 MB of zero bytes (10 MB with `--quick`) to
Cloudflare's speed test endpoint, `https://speed.cloudflare.com/__up`, which
is answered by the nearest Cloudflare location.

**Latency.** The TCP connect time (one round trip, DNS time taken off) to
Cloudflare DNS (`one.one.one.one`), Google DNS (`dns.google`), Quad9 DNS
(`dns.quad9.net`), all anycast, and to VeloRDP in Amsterdam
(`ping.velordp.cloud:8443`). Five tries each (three with `--quick`); the
median is shown. ICMP ping is not used because it needs root or special
permissions in many containers.

## Options

| Option | What it does |
| --- | --- |
| `--quick` | Shorter tests and four network locations instead of ten. About a minute. |
| `--no-upload` | Keep the result on your server: nothing is sent and there is no share link. |
| `--no-net` | Skip the network tests. |
| `--no-disk` | Skip the disk test. |
| `--json` | Print the result as JSON on stdout. Progress and the summary go to stderr. |
| `--disk-dir DIR` | Run the disk test in `DIR`. |
| `-h`, `--help` | Show the help. |
| `-v`, `--version` | Show the version. |

## Privacy: what is sent and stored

Nothing leaves your server unless the result is shared, and sharing is one
step you can skip with `--no-upload`.

At the end of a run, the script prints what it is about to send. In a terminal
it then waits 5 seconds, so you can press Ctrl+C to keep the result private.
Then it POSTs the JSON result to `https://velordp.cloud/api/bench` and prints
two links: the share link and a private delete link.

**Sent:** the test numbers, the CPU model, core count and clock speed, RAM,
swap and disk size, the virtualization type, the OS name, kernel version and
architecture, whether IPv4 and IPv6 work, and the script version. That is the
whole payload; see [JSON output](#json-output) for its exact shape.

**Not sent:** the hostname, IP addresses, user names, folder paths (the disk
test folder is shown on your screen only), serial numbers, or anything about
the files and programs on the server.

**Stored by VeloRDP:** the result, the time it arrived, and the country the
upload came from as Cloudflare reports it (two letters, such as `NL`). Your
IP address is not stored with the result. Like for any request to the site,
it is used briefly to limit how many results one address can share (5 per 10
minutes, 30 per day).

**Who can see it:** anyone you give the link to. The link holds a random
16-character code, results are not listed anywhere, and the pages ask search
engines not to index them.

**Deleting it:** open the delete link and press Delete, or:

```sh
curl -X DELETE -H "Authorization: Bearer <key>" https://velordp.cloud/api/bench/<id>
```

The key is the part after `#delete=` in the delete link. Only a hash of it is
stored, so keep the link: without it a result cannot be deleted by you.

## Requirements

- Linux, any distribution: tested on Debian, Ubuntu, Rocky Linux and Alpine.
- A POSIX shell: bash, dash or busybox ash.
- Standard tools: awk, sed, df, dd, sort, head and mktemp (busybox has them).
- curl for the network tests and the upload. Without curl the network tests
  are skipped, and the upload uses wget if it is there.
- Optional, recommended: **fio** for the disk test and **sysbench** for the
  CPU test. The script never installs them; for example
  `apt install fio sysbench`, `dnf install fio sysbench` (sysbench is in
  EPEL) or `apk add fio`.

Root is not needed. As a normal user every test runs, except the dd read test
on a disk that refuses direct I/O.

The script installs nothing and writes only to a temporary folder and one test
file, which it removes when it ends, also on Ctrl+C. It reads nothing from
stdin, so `curl ... | bash` is safe from commands eating the rest of the
script, and a download that is cut short runs nothing at all.

## Data use and run time

| | Full run | `--quick` |
| --- | --- | --- |
| Time | 2 to 3 minutes | about 1 minute |
| Download | up to about 1 GB (each location stops at 6 s or 100 MB) | up to about 350 MB |
| Upload | 25 MB | 10 MB |
| Disk writes | a 1 GiB test file, plus what fio writes in 32 s | a 256 MiB file |

On a metered connection, use `--quick` or `--no-net`.

## JSON output

`--json` prints the result on stdout; it is also exactly what is uploaded.

```json
{
  "schema": 1,
  "tool": "vps-benchmark",
  "version": "1.0.0",
  "mode": "full",
  "duration_s": 132,
  "system": {
    "os": "Ubuntu 24.04.3 LTS", "kernel": "6.6.87.2-microsoft-standard-WSL2", "arch": "x86_64",
    "virt": "wsl", "cpu_model": "11th Gen Intel(R) Core(TM) i7-11700 @ 2.50GHz",
    "cpu_cores": 16, "cpu_mhz": 2496, "aes": true, "vmx": true,
    "ram_mb": 7940, "swap_mb": 8192, "disk_gb": 1006.9, "ipv4": true, "ipv6": false
  },
  "cpu": { "method": "awk-gawk", "single": 63.5, "multi": 346.1, "threads": 16 },
  "disk": {
    "method": "fio", "fs": "ext4", "size_mb": 1024, "engine": "psync", "direct": true,
    "fio": [
      { "bs": "4k", "read_iops": 3981, "write_iops": 4025, "read_kbs": 15922, "write_kbs": 16100 }
    ]
  },
  "network": {
    "ip": 4,
    "download": [
      { "id": "velordp-ams", "name": "VeloRDP", "location": "Amsterdam, NL", "region": "EU", "mbps": 87.0, "rtt_ms": 28.2 }
    ],
    "upload": [ { "id": "cloudflare", "name": "Cloudflare", "location": "Nearest edge", "mbps": 92.4 } ],
    "latency": [ { "id": "cloudflare-dns", "name": "Cloudflare DNS", "location": "Anycast", "ms": 5.7, "lost": 0 } ]
  },
  "notes": ["sysbench-missing"]
}
```

Units: `ram_mb` and `swap_mb` in MiB, `disk_gb` in GiB, fio `*_kbs` in KiB/s
as fio reports them, dd `*_mbs` in MB/s, `mbps` in Mbit/s, times in ms.
`null` means not measured or failed. A skipped section (`--no-disk`,
`--no-net`) is `null`. `notes` holds short codes such as `fio-missing`,
`sysbench-missing`, `disk-no-direct` or `ipv6-only` that explain how a run
differed from a standard one.

## Reading the results

- **CPU:** compare sysbench scores with sysbench scores, and built-in scores
  only with results from the same awk.
- **Disk:** 4k random IOPS show how the disk copes with databases and many
  small files; 1m throughput shows large sequential work. Results without
  direct I/O, or from dd, are not comparable with fio results that used it.
- **Network:** each location is one connection. Far away, one connection
  speeds up slowly, so it shows less than the port speed: that is what one
  download from that region gets, not the limit of the port. Shared hosts,
  busy test servers and the time of day all move these numbers; run it twice
  before drawing conclusions.
- Results on the share page are uploaded by whoever ran the script and are
  not checked by anyone.

## Contributing

Bug reports, new test locations and fixes are welcome: see
[CONTRIBUTING.md](CONTRIBUTING.md). Please keep it plain POSIX shell, and run
ShellCheck before sending a change.

## License

[MIT](LICENSE), copyright VeloRDP.

vps-benchmark by VeloRDP - fast VPS and containers in Amsterdam
([velordp.cloud](https://velordp.cloud)).
