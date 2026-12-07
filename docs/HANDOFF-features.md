# Missing features (started 2026-12-07)

Maintainer: implement all of these and whatever dkbuild reports, then release.
regex-zig and dkman may be changed too; a regex-zig release means updating
util-core and dkman (dkman also builds against util-core, for `less`).

Branches: util-core `features`; util-unix `structured-output`.
Library changes should be additive (dkman uses `util_core`).

## util-core

- [x] `wc --files0-from`, `--total`
- [ ] `tac -r`
- [ ] `nl` numbering style `pBRE`
- [ ] `tail --max-unchanged-stats`
- [ ] `find -files0-from`
- [ ] `seq -f %a`
- [ ] `chroot --userspec`, `--groups`
- [ ] `cp --reflink`
- [ ] `mv --exchange`
- [ ] `sort`: external merge (`-S`, `-T`, `--batch-size`, `--compress-program`), `--parallel`
- [ ] `less`: regex search, `:n`/`:p`, marks, numeric prefixes, `+CMD`, `LESS`
- [ ] `tree`: `-H`, `--gitignore`, `--fromfile`, `--info`
- [ ] `du`: optional dust-style view (SPECS 8.3)
- [ ] locale and multibyte support (design first)
- [ ] docs: `status.md` and `architecture.md` are out of date

## util-unix

- [ ] `sh`: remaining `ulimit` limits
- [ ] `hostname -A`, `-I`
- [ ] `runcon -c`
- [ ] `id -Z`
- [ ] `stty` arbitrary baud rates

Needs the maintainer's word first, because a rule or decision says otherwise:
`sh` extensions beyond POSIX (`read -t`/`-n`, `printf -v`; SPECS 3), `who` and
`pinky` reading systemd-logind, account lookup beyond `/etc/passwd` and
`/etc/group` (decision 0004).

## From dkbuild

Asked its session on 2026-12-07; no answer yet.

## Release

util-core `docs/release.md`, util-unix `docs/release.md`; regex-zig and dkman
as needed.
