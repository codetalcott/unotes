"""The search: an FTS5 index over the corpus in an in-memory SQLite
database, and the order a query's matches come in.

`App` builds one beside its corpus, in `make`: once per worker, loop or pool
thread, because a connection belongs to the thread that opened it
(AGENTS.md). Nothing writes to it afterwards, so every view stays
`add_read`.

The tokenizer is `trigram`, so a word matches inside a longer one, as the
byte scan before it did: "coac" finds "coach". Case is ignored. A word, or
a whole query, of one or two characters matches nothing on its own.

A query's matches come in two parts. First come the notes holding the whole
query as one string, which is what the scan found. Then come the notes
holding any of the query's words, which the scan never found: it took
"town college" as one string. Each part is in bm25 order, then corpus order.
SOAK_LOG.md has why, and what it cost.

A query comes from a request and may not be UTF-8. One that is not, or that
holds a NUL byte, matches nothing: no note holds a NUL, and FTS5's query
parser stops at one ("unterminated string"). Every string reaches FTS5
inside double quotes, so no query is read as FTS5's own syntax.
"""

from std.time import perf_counter_ns

from m0_sqlite import Connection, open_memory

from corpus import Corpus, Filter
from sources import strip_space

comptime INDEX = (
    "CREATE VIRTUAL TABLE hay USING fts5("
    "note, keywords, source, comment, tokenize = 'trigram')"
)
comptime FILL = (
    "INSERT INTO hay(rowid, note, keywords, source, comment)"
    " VALUES (?1, ?2, ?3, ?4, ?5)"
)
comptime RANKED = (
    "SELECT rowid FROM hay WHERE hay MATCH ?2 ORDER BY"
    " rowid NOT IN (SELECT rowid FROM hay WHERE hay MATCH ?1), bm25(hay), rowid"
)
"""`?1` is the whole query, `?2` the whole query OR each of its words. A
note's rowid is its index in the corpus, plus one."""


def _is_word_byte(b: UInt8) -> Bool:
    """ASCII letters and digits, and every byte of a non-ASCII character."""
    return b >= 0x80 or (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (
        b >= 97 and b <= 122
    )


def _lower(s: String) -> String:
    """ASCII-lowered copy; bytes above 0x7F pass through."""
    var src = s.as_bytes()
    var out = List[UInt8](capacity=len(src))
    for i in range(len(src)):
        var b = src[i]
        if b >= 65 and b <= 90:
            b += 32
        out.append(b)
    return String(unsafe_from_utf8=Span(out))


def words(q: String) -> List[String]:
    """The words of a UTF-8 query, in order, each once, ASCII case ignored.

    A word is a run of ASCII letters and digits or of bytes above 0x7F, so
    a run always ends at an ASCII byte and never splits a character."""
    var out = List[String]()
    var seen = List[String]()
    var b = q.as_bytes()
    var start = -1
    for i in range(len(b) + 1):
        if i < len(b) and _is_word_byte(b[i]):
            if start < 0:
                start = i
            continue
        if start < 0:
            continue
        var word = String(unsafe_from_utf8=b[start:i])
        start = -1
        var low = _lower(word)
        var known = False
        for j in range(len(seen)):
            if seen[j] == low:
                known = True
                break
        if not known:
            seen.append(low^)
            out.append(word^)
    return out^


def quoted(s: String) -> String:
    """`s` as one FTS5 string: in double quotes, each one inside doubled."""
    var out = String('"')
    var b = s.as_bytes()
    var start = 0
    for i in range(len(b)):
        if b[i] == 34:
            out += String(unsafe_from_utf8=b[start : i + 1])
            out += '"'
            start = i + 1
    out += String(unsafe_from_utf8=b[start:])
    out += '"'
    return out^


def either(whole: String) -> String:
    """The FTS5 query for every note the list shows: the whole query, or any
    of its words."""
    var out = quoted(whole)
    var ws = words(whole)
    for i in range(len(ws)):
        out += " OR "
        out += quoted(ws[i])
    return out^


def _joined(values: List[String]) -> String:
    var out = String()
    for i in range(len(values)):
        if i > 0:
            out += "\n"
        out += values[i]
    return out^


struct Search(Movable):
    """The index, built from a corpus and only read after."""

    var db: Connection
    var build_us: Int
    """What building it cost, for `make` to print."""

    def __init__(out self, corpus: Corpus) raises:
        var started = perf_counter_ns()
        var db = open_memory()
        try:
            db.execute(INDEX)
        except e:
            raise Error(String(
                "the search index needs SQLite's FTS5 with the trigram",
                " tokenizer (SQLite 3.34 or later, built with FTS5), and ",
                db.library_path(), " refused it: ", e,
            ))
        db.begin()
        var fill = db.prepare(FILL)
        for i in range(len(corpus)):
            fill.bind_int(1, i + 1)
            fill.bind_text(2, corpus.notes[i])
            fill.bind_text(3, _joined(corpus.keywords[i]))
            fill.bind_text(4, corpus.sources[i])
            fill.bind_text(5, corpus.comments[i])
            _ = fill.step()
            fill.reset()
        fill.finalize()
        db.commit()
        self.db = db^
        self.build_us = Int((perf_counter_ns() - started) // 1000)

    def ranked(self, q: String) raises -> List[Int]:
        """Corpus indexes of the notes `q` matches, in the order above.
        Nothing for a query that is not UTF-8, holds a NUL byte, or is only
        whitespace."""
        try:
            _ = String(from_utf8=q.as_bytes())
        except:
            return List[Int]()
        var b = q.as_bytes()
        for i in range(len(b)):
            if b[i] == 0:
                return List[Int]()
        var whole = strip_space(q)
        if whole.byte_length() == 0:
            return List[Int]()
        var stmt = self.db.prepare(RANKED)
        stmt.bind_text(1, quoted(whole))
        stmt.bind_text(2, either(whole))
        var out = List[Int]()
        while stmt.step():
            out.append(stmt.column_int(0) - 1)
        return out^


def matching(corpus: Corpus, search: Search, want: Filter) raises -> List[Int]:
    """What the list shows for `want`: every facet applied, in corpus order
    when there is no query, and in the search's order when there is."""
    if want.searching():
        return corpus.select(want, search.ranked(want.q))
    return corpus.select(want, corpus.every())
