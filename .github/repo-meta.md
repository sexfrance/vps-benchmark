# Repository metadata

Settings to enter on GitHub (Settings > General, and the "About" box on the
repository page) when the repository is published. Not used by the code.

## Name

vps-benchmark

## Description (350 characters at most)

Free, open-source one-line VPS benchmark and Linux server benchmark: CPU (sysbench or built-in), fio disk IOPS, network speed and latency to Europe, the US and Asia, with a shareable result link. Plain POSIX sh for bash, dash and Alpine. Installs nothing. A lightweight YABS and bench.sh alternative by VeloRDP.

(311 characters)

## Website

https://velordp.cloud/bench

## Topics (20)

vps, benchmark, server-benchmark, vps-benchmark, linux, bash, shell-script,
fio, sysbench, network-benchmark, network-speed-test, disk-benchmark, yabs-alternative,
bench-sh, devops, selfhosted, sysadmin, performance, cloud, hosting

## Social preview image

Optional: a 1280x640 image, for example a screenshot of a result page from
https://velordp.cloud/bench.

## Other settings

- Features: Issues on, Discussions optional, Wiki off, Projects off.
- Pull requests: allow squash merging; delete head branches automatically.
- Branch protection on `main`: require the CI checks to pass.

Not listed on purpose: `iperf3`. The script does not use iperf3 (public iperf3
servers are often busy, so it downloads public test files over HTTPS instead).
