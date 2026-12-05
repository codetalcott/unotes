"""The corpus: the invented sample loaded whole, the facets.

Everything here reads `data/sample.sql` and `data/sample-theme-map.md`,
which are committed and invented, so this passes on a checkout that has
never seen the real notes. How they are read is `test_sources.mojo`'s; the
query is `test_search.mojo`'s.
"""

from std.testing import TestSuite, assert_equal

from corpus import Corpus, Filter, page_count
from sources import load_corpus, repeating

comptime NOTES = "data/sample.sql"
comptime THEMES = "data/sample-theme-map.md"


def _sample() raises -> Corpus:
    return load_corpus(NOTES, THEMES)


def test_the_sample_loads_whole() raises:
    var c = _sample()
    assert_equal(len(c), 12)
    assert_equal(len(c.theme_titles), 2)
    assert_equal(c.ids[0], 1)
    assert_equal(c.find(12), 11)
    assert_equal(c.find(99), -1)


def test_a_multi_valued_field_is_every_value() raises:
    var c = _sample()
    var i = c.find(11)
    assert_equal(len(c.eras[i]), 2)
    assert_equal(c.eras[i][0], "1990s")
    assert_equal(c.eras[i][1], "1960s")
    assert_equal(len(c.institutions[i]), 2)
    # A note with no era has no values, not one empty one.
    assert_equal(len(c.eras[c.find(8)]), 0)
    assert_equal(len(repeating("")), 0)


def test_a_facet_counts_a_two_valued_note_under_both() raises:
    var c = _sample()
    var want = Filter()
    want.kind = String("Press")
    assert_equal(len(c.select(want, c.every())), 2)
    want.kind = String("Students")
    assert_equal(len(c.select(want, c.every())), 4)
    # The era facet is by name, the others by count.
    assert_equal(c.era_facet.values[0], "1890s")
    assert_equal(c.kind_facet.values[0], "Students")
    assert_equal(c.kind_facet.counts[0], 4)


def test_filters_narrow_together() raises:
    var c = _sample()
    var want = Filter()
    want.era = String("1890s")
    want.institution = String("Harrow")
    assert_equal(len(c.select(want, c.every())), 5)
    want.keyword = String("athletics")
    var got = c.select(want, c.every())
    assert_equal(len(got), 1)
    assert_equal(c.ids[got[0]], 10)
    want.commented = True
    assert_equal(len(c.select(want, c.every())), 0)


def test_facets_keep_the_order_they_are_given() raises:
    var c = _sample()
    var want = Filter()
    want.institution = String("Harrow")
    var order: List[Int] = [c.find(10), c.find(4), c.find(2), c.find(1)]
    var got = c.select(want, order)
    assert_equal(len(got), 3)
    assert_equal(c.ids[got[0]], 10)
    assert_equal(c.ids[got[1]], 2)
    assert_equal(c.ids[got[2]], 1)


def test_themes_cite_notes_both_ways() raises:
    var c = _sample()
    assert_equal(len(c.theme_notes[0]), 4)
    var citing = c.themes_citing(10)
    assert_equal(len(citing), 1)
    assert_equal(c.theme_numbers[citing[0]], 1)
    assert_equal(len(c.themes_citing(12)), 0)


def test_pages() raises:
    assert_equal(page_count(0), 1)
    assert_equal(page_count(25), 1)
    assert_equal(page_count(26), 2)
    assert_equal(page_count(535), 22)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
