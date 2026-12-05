# unotes

A reader for a research-notes corpus — faceted, searched in memory, behind
one login. One compiled Mojo binary on the [`m0`](https://m0serve.dev/mojo/)
framework, server-rendered and swapped in place by htmx 4; no Python at run
time. Scaffolded with `uvx m0 new unotes` from the published `m0 0.1.0`;
on `m0 0.4.0` since 2026-09-30, whose `m0_http.login` is the login.
Deployed at https://unotes.fly.dev (one Fly machine; the login is the owner's).

This repository holds **no notes**. `data/sample.sql` and
`data/sample-theme-map.md` are invented, and are what the tests, `smoke.sh`
and CI read. The real input is the owner's `notes.sqlite` and
`theme-map.md`, which the app reads itself through `m0_sqlite` — the
database read-only, never written. Their copies in `data/` are gitignored,
and `smoke.sh` and CI fail if either is ever tracked.

    uv sync
    uv run m0 test                  # 46 tests, no link, no server
    ./smoke.sh                      # build, serve the sample, probe the wire
    ./serve.sh                      # the real notes at http://localhost:8080

`./serve.sh [PORT]` reads the real notes where they live, and works from
any directory. It serves on 127.0.0.1 only (the host's default, 0.0.0.0,
puts the notes on the local network), states `UNOTES_SECURE=0`, makes a
fresh key, and builds first when `src/` has changed. Where the notes are,
and the password you sign in with as `reader`, come from `.env.local`,
which is gitignored; `smoke.sh` and CI fail if it is ever tracked:

    UNOTES_NOTES=PATH/notes.sqlite
    UNOTES_THEMES=PATH/ideas/theme-map.md
    UNOTES_PASSWORD=...

The environment wins over the file, so
`UNOTES_NOTES=data/sample.sql UNOTES_THEMES=data/sample-theme-map.md ./serve.sh`
serves the sample.

With neither variable the server reads `data/notes.sqlite` and
`data/theme-map.md` when they are there, else the sample, and prints which.
An image needs them there. `VACUUM INTO` makes the database's copy: one
consistent file in rollback-journal mode, which the image's read-only
directory can open (a `.backup` of a WAL database stays WAL, and cannot):

    rm -f data/notes.sqlite
    sqlite3 PATH/notes.sqlite "VACUUM INTO 'data/notes.sqlite'"
    cp PATH/ideas/theme-map.md data/theme-map.md

`tools/export.py` is gone, and with it the export's `data/notes.jsonl` and
`data/themes.jsonl`: delete them. While the old export is there and the
database is not, the server refuses to start rather than serve the sample
in its place; an image refuses to build while the old export is in `data/`
at all. libsqlite3 is opened at run time: macOS has one, the image
installs `libsqlite3-0`, and `M0_LIBSQLITE3` names another.

A search lists first the notes holding the whole query as typed, then the
notes holding any of its words, each part best match first (bm25).
- It is case-blind, and reads a note's text, source, comment and keywords.
- A word matches inside a longer one: `coac` finds `coach`.
- A word or query of one or two characters matches nothing on its own.

The index is SQLite's FTS5 with its trigram tokenizer, built in memory when
the server starts, one per worker or thread, so the SQLite it opens needs
FTS5 and version 3.34 or later. macOS's has it, and Debian 12's and Ubuntu
24.04's packages are built with it. A server whose SQLite lacks it refuses
to start (exit 78), naming the library. `SOAK_LOG.md` has what the change
cost.

The server refuses to start (exit 78) without `UNOTES_KEY` (32+ bytes),
`UNOTES_PASSWORD` and `UNOTES_SECURE` (`1` behind TLS, as `deploy/fly.toml`
states it; `0` over plain http such as `http://localhost`; anything else
is refused), and `--doctor` refuses the same, so `uv run m0 doctor` needs
all three once `bin/server` exists.
`UNOTES_USER` (default `reader`), `UNOTES_TTL` (seconds, default 12 h, at
most 400 days) and `UNOTES_KEY_PREV` (rotation, 32+ bytes) are optional.

`src/server.mojo`'s docstring has the routes. `AGENTS.md` is the framework's
rules for an agent; `SOAK_LOG.md` is the running record of building this on
the documented path — what failed, what the docs got wrong, what was
measured. `tools/browse.py BASE_URL` walks the app in a real browser
(`uv run --no-project --with playwright python tools/browse.py …`; it signs
in as `reader` / `probe-pass`). `deploy/README.md` has the image and Fly.
