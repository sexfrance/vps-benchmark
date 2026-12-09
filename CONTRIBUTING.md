# Contributing to vps-benchmark

Thank you for helping. Bug reports, new test locations, support for more
systems and clearer wording are all welcome.

## Reporting a problem

Open an issue with the bug report template. The most useful things to include:

- the distribution and version, and whether it is a VPS, a container or a
  dedicated server;
- the full output of the run (remove anything you consider private);
- the output of `bash vps-benchmark.sh --quick --no-upload --json`, if the
  problem is a wrong number.

Security problems (for example a way to make the script run something it
should not, or a problem with the result pages) should not go in a public
issue. Email `support@velordp.cloud` with "vps-benchmark security" in the
subject instead.

## Making a change

1. Keep it **plain POSIX shell**. The script must run with bash, dash and
   busybox ash. `local` is the one exception, because all of them support it.
   No arrays, no `[[ ]]`, no `echo -e`, no process substitution.
2. **Install nothing** and **write nothing** outside the temporary folder and
   the disk test file, and make sure both are removed on every exit path.
3. Nothing may read from stdin: the script arrives on stdin with
   `curl ... | bash`. `main` runs with stdin from `/dev/null`; keep it that way.
4. Indent with tabs, write comments and messages in plain English, and keep
   output lines under 80 columns where you can.
5. Run the checks below, then open a pull request that says what changed and
   how you tested it.

## Checks

```sh
shellcheck vps-benchmark.sh tests/smoke.sh   # must be clean
bash -n vps-benchmark.sh
dash -n vps-benchmark.sh
sh tests/smoke.sh bash                       # needs jq; no network, no upload
sh tests/smoke.sh sh --net                   # with the network tests
```

CI runs ShellCheck and the smoke test in Debian, Ubuntu, Rocky Linux and
Alpine containers, with and without fio and sysbench, and as a normal user.

To try the upload against a local copy of the site instead of velordp.cloud,
set `VPS_BENCHMARK_API`, for example
`VPS_BENCHMARK_API=http://localhost:3000/api/bench bash vps-benchmark.sh --quick`.

## Adding a network test location

A new download location must be:

- a file its owner publishes for speed tests (a looking glass or a speed
  test page), served over HTTPS, without a login;
- 100 MB or smaller (the script stops at 6 seconds in any case);
- in a region or network that adds something the list does not have yet.

Add a line to `DL_TARGETS` with a short lower-case id (letters, digits and
dashes, up to 32 characters), the provider, the location as "City, CC", the
region (`EU`, `NA`, `SA`, `AS`, `OC`, `AF`, `ME` or `ANY`), the URL, and `1`
if it should also run with `--quick` (keep `--quick` to about four
locations). Update the table in the README too.

## The JSON result

The JSON shape is versioned by `schema`. The share page checks every field
strictly and refuses unknown fields, so a change to the shape needs a new
schema number, and the site must accept it before a script that sends it is
published. Open an issue first if your change needs that.

## Releasing

1. Update `VERSION` in `vps-benchmark.sh` and add a section to
   `CHANGELOG.md`.
2. Tag the release (`git tag v1.0.1 && git push --tags`) and create a GitHub
   release from the tag.
3. The one-liner serves the copy at `https://velordp.cloud/bench.sh`; it is
   updated from this repository with the website's next deploy.
