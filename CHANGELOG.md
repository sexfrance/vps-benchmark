# Changelog

All notable changes to vps-benchmark. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/). The JSON result has its own
`schema` number, which changes only when its shape does.

## [1.0.0] - 2026-12-10

First release.

### Added

- System information: CPU model, cores, clock, AES-NI and VM-x/AMD-V, RAM,
  swap, disk size, virtualization type, OS, kernel, IPv4 and IPv6.
- CPU test with sysbench (`--cpu-max-prime=10000`, one thread and all cores),
  or a built-in awk test with the same algorithm when sysbench is missing.
- Disk test with fio (random 50/50 read/write at 4k, 64k, 512k and 1m, queue
  depth 64, direct I/O), with an automatic engine choice, or a sequential dd
  test when fio is missing.
- Network tests: single-stream HTTPS downloads from ten locations in Europe,
  North America, Asia and Oceania, an upload to Cloudflare's nearest edge, and
  TCP latency to Cloudflare, Google and Quad9 DNS and to Amsterdam.
- Shareable result link at velordp.cloud/bench, with a private delete link,
  a 5-second chance to cancel, and `--no-upload` to skip it.
- Options `--quick`, `--no-net`, `--no-disk`, `--no-upload`, `--json`,
  `--disk-dir`.
- Runs with bash, dash and busybox ash, as root or a normal user, installs
  nothing and removes its temporary files.

[1.0.0]: https://github.com/sexfrance/vps-benchmark/releases/tag/v1.0.0
