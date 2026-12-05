"""The search: the invented sample indexed whole, queried as the list does.

Every expected order here was computed independently, by a Python replica
of the index over the same sample (`sqlite3`, the trigram tokenizer, the
same query), not read off this implementation.
"""

from std.testing import TestSuite, assert_equal, assert_false, assert_true

from corpus import Corpus, Filter
from search import Search, either, matching, quoted, words
from sources import load_corpus


def _sample() raises -> Corpus:
    return load_corpus("data/sample.sql", "data/sample-theme-map.md")


def _found(c: Corpus, s: Search, q: String) raises -> List[Int]:
    """The note ids the list shows for `q` alone, in its order."""
    var want = Filter()
    want.q = q
    var got = matching(c, s, want)
    var ids = List[Int]()
    for i in range(len(got)):
        ids.append(c.ids[got[i]])
    return ids^


def _is(got: List[Int], expected: List[Int]) raises:
    assert_equal(len(got), len(expected))
    for i in range(len(got)):
        assert_equal(got[i], expected[i])


def _holds(got: List[Int], id: Int) -> Bool:
    for i in range(len(got)):
        if got[i] == id:
            return True
    return False


def test_a_query_is_case_blind_and_reads_source_comment_and_keywords() raises:
    var c = _sample()
    var s = Search(c)
    _is(_found(c, s, "DEPOT"), [2])
    _is(_found(c, s, "lantern"), [10, 2])  # a source
    _is(_found(c, s, "faculty simply"), [2])  # a comment
    _is(_found(c, s, "chapel"), [6])  # a keyword, and the note's own text
    _is(_found(c, s, "zzzz"), [])


def test_a_word_matches_inside_a_longer_one() raises:
    var c = _sample()
    var s = Search(c)
    _is(_found(c, s, "coac"), [10])
    _is(_found(c, s, "lant"), [10, 2])


def _corpus_of(notes: List[String]) -> Corpus:
    """Notes with nothing but their text, ids from 1."""
    var c = Corpus()
    for i in range(len(notes)):
        c.add_note(
            i + 1, note=notes[i], source=String(""), date=String(""),
            comment=String(""), entered=String(""), keywords=List[String](),
            kinds=List[String](), institutions=List[String](), eras=List[String](),
        )
    c.finish()
    return c^


def test_the_notes_holding_the_whole_query_come_first() raises:
    var c = _sample()
    var s = Search(c)
    # Only note 10 says "the paper"; note 5 says "student paper" 59 times.
    _is(_found(c, s, "the paper"), [10, 5, 3, 9, 1, 2, 6, 4, 11, 8, 7])
    _is(_found(c, s, "with note"), [6, 8, 11, 12, 2, 5, 1])


def test_holding_the_whole_query_outranks_any_word_alone() raises:
    # bm25 alone ranks note 2 first: it is short and full of "paper" and of
    # "the" (inside "other", "there", "then", "them"). Only note 1 says "the
    # paper", once, in a long note. On the sample, bm25 already agrees with
    # this order, so only a corpus built for it shows the rule at work.
    var pad = String(
        "Members argued about fees, scholarships, dormitories, chapel,",
        " athletics, alumni, trustees, debating, examinations and boarding",
        " houses until midnight.",
    )
    var notes: List[String] = [
        String("Someone read the paper aloud. ", pad, " ", pad),
        String("Other papers there, then papers, them papers: paperwork."),
        String("Trustees met in March."),
        String("A dormitory burned in 1902."),
        String("Students struck over chapel rules."),
        String("Alumni funded a gymnasium."),
    ]
    var c = _corpus_of(notes)
    var s = Search(c)
    _is(_found(c, s, "the paper"), [1, 2])


def test_any_word_matches_where_the_whole_query_does_not() raises:
    var c = _sample()
    var s = Search(c)
    # The byte scan found nothing for either.
    _is(_found(c, s, "town college"), [1, 8, 2])
    _is(_found(c, s, "simply faculty"), [2])


def test_a_word_of_under_three_characters_matches_nothing_alone() raises:
    var c = _sample()
    var s = Search(c)
    _is(_found(c, s, "U"), [])
    _is(_found(c, s, "of"), [])
    _is(_found(c, s, "U trustees"), [3])


def test_no_query_is_read_as_fts5_syntax() raises:
    var c = _sample()
    var s = Search(c)
    _is(_found(c, s, 'say "hi" (* AND'), [10, 5, 8, 1])
    var odd: List[String] = ["-chapel", "chapel*", "^chapel", "NEAR(chapel)"]
    for i in range(len(odd)):
        _is(_found(c, s, odd[i]), [6])
    _is(_found(c, s, "note:chapel"), [6, 8, 11, 12, 2])


def test_a_query_not_utf8_or_holding_a_nul_matches_nothing_and_traps_nothing() raises:
    var c = _sample()
    var s = Search(c)
    var bad: List[UInt8] = [UInt8(0x80), UInt8(0xC3), UInt8(0x28)]
    _is(_found(c, s, String(unsafe_from_utf8=Span(bad))), [])
    var nul: List[UInt8] = [UInt8(99), UInt8(104), UInt8(97), UInt8(112), UInt8(101), UInt8(108), UInt8(0)]
    _is(_found(c, s, String(unsafe_from_utf8=Span(nul))), [])


def test_whitespace_is_no_query() raises:
    var c = _sample()
    var s = Search(c)
    var want = Filter()
    want.q = String(" \t ")
    assert_false(want.searching())
    _is(_found(c, s, " \t "), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])
    want.q = String(" x")
    assert_true(want.searching())


def test_the_facets_apply_in_the_searchs_order() raises:
    var c = _sample()
    var s = Search(c)
    var want = Filter()
    want.era = String("1890s")
    want.institution = String("Harrow")
    want.q = String("COACH")
    var got = matching(c, s, want)
    assert_equal(len(got), 1)
    assert_equal(c.ids[got[0]], 10)


def test_words_and_quoting() raises:
    var ws = words("Chapel, chapel; L’église 1930s")
    assert_equal(len(ws), 3)
    assert_equal(ws[0], "Chapel")
    assert_equal(ws[1], "L’église")
    assert_equal(ws[2], "1930s")
    assert_equal(len(words(" -- ")), 0)
    assert_equal(quoted('say "hi"'), '"say ""hi"""')
    assert_equal(either("a b"), '"a b" OR "a" OR "b"')


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
