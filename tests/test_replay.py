import pytest

from analysis import replay as lab


def events(*items):
    return [dict(ticks=t, row=row, on=on) for t, row, on in items]


def test_frozen_results():
    assert lab.render() == lab.REPORT.read_text(encoding="utf-8")


def test_directions_use_the_same_population():
    table = lab.read("directions")
    assert lab.total(table, "count") == 163
    matched = [r for r in table if r["support"] != "none"]
    assert lab.total(matched, "count") == 100
    for field, expected in (("hidden", 98), ("target", 50)):
        assert lab.total([r for r in matched if r["observed"] == r[field]], "count") == expected


def test_lease_expires_first_and_denial_does_not_extend_it():
    seq = events((0, 1, 1), (6000, 2, 1), (12000, 1, 0), (18000, 2, 0), (24000, 1, 1))
    result = list(lab.replay(seq, "TIMER"))
    assert "".join(s for s, _, _ in result) == "DU--D"
    assert all(started for _, started, _ in result)


def test_order_distinguishes_release_policies():
    seq = [r for r in lab.read("chain") if r["block"] == "1"]
    for rule, expected in (("EDGE", "UDUDU-UD"), ("STATE", "UDUDU--D")):
        assert "".join(s for s, _, _ in lab.replay(seq, rule)) == expected


def test_same_row_reentry_and_neighbor():
    seq = events((0, 1, 1), (5000, 2, 1), (10000, 2, 0))
    assert list(lab.replay(seq, "EDGE"))[-1] == ("U", False, 1)
    assert list(lab.replay(seq, "FIX")) == [("-", True, 1), ("-", True, 2), ("-", True, 2)]


@pytest.mark.parametrize("second", [(0, 2, 0), (1, 1, 1), (1, 3, 0)])
def test_invalid_events(second):
    with pytest.raises(ValueError):
        list(lab.replay(events((0, 1, 1), second), "EDGE"))


def test_alignment_boundary_and_ambiguous_clock():
    ref = [dict(t_ms=t) for t in (0, 25.05, 25.051, 50)]
    clock = [dict(t_ms=0, signal="U"), dict(t_ms=100, signal="D")]
    assert [v for v, _ in lab.align(ref, clock)] == ["U", "U", "?", "?"]
    assert list(lab.align(ref, clock, tolerance=50))[-1] == ("U", -50)
    with pytest.raises(ValueError):
        list(lab.align(ref, clock + clock[-1:]))


@pytest.mark.parametrize("field,value", [
    ("starts", "7"), ("returns", "7"), ("enlarged", "7"), ("kept", "6"),
    ("max_gap_ms", "50.101"), ("duplicates", "1"), ("singles", "1"),
    ("trail", "->U>-"), ("path", "U|-|-|-|-|-|-|-"), ("final_ok", "0"),
])
def test_fix_rejects_regressions(field, value):
    scene = next(r for r in lab.read("scenes") if r["mode"] == "FIX")
    lab.check_scene(dict(scene, max_gap_ms="50.1"))
    with pytest.raises(ValueError):
        lab.check_scene(dict(scene, **{field: value}))


def test_expansion_is_not_a_start_event():
    failures = [r for r in lab.read("busy") if r["run"] == "primary"]
    assert len(failures) == 4
    assert sum(float(r["area_pct"]) > 20 for r in failures) == 2


def test_simulator_schedule_matches_primary_scenes():
    import ast

    source = lab.ROOT / "simulation/KnobReplay/KnobReplayHost/Host.swift"
    body = source.read_text(encoding="utf-8").split("let schedule:", 1)[1]
    literal = body.split("=", 1)[1].split("var mode:", 1)[0].strip()
    schedule = ast.literal_eval(literal.replace("true", "True").replace("false", "False"))
    primary = [r for r in lab.read("scenes") if r["run"] == "primary"]
    for (mode, sequence, initial, times), row in zip(schedule, primary, strict=True):
        assert mode == row["mode"]
        assert len(sequence) == len(times) == int(row["changes"])
        assert set(sequence) <= {1, 2}
        assert len(initial) == 4 and not initial[0] and not initial[3]
        assert times[0] == 0 and all(a < b for a, b in zip(times, times[1:]))
    assert sum(len(item[1]) for item in schedule) == 150
    assert sum(len(item[1]) for item in schedule if item[0] == "FIX") == 33


def test_posthoc_keeps_the_false_positive_and_miss():
    cases = {r["case"]: r for r in lab.read("posthoc") if r["mode"] == "PRE"}
    assert cases["S"]["observed"] == cases["S"]["sampled"] == "D-"
    assert cases["C8"]["strict"] == "0"
    assert cases["C8"]["observed"] == "--" and cases["C8"]["sampled"] == "D-"
    assert cases["A"]["observed"] == "-DDD" and cases["A"]["sampled"] == "----"


def test_english_report_uses_same_table_values():
    report = lab.render("en")
    assert report == lab.REPORT_EN.read_text(encoding="utf-8")

    def rows(text):
        return [line for line in text.splitlines()
                if line.startswith("| ") and ("/" in line or line.startswith(("| S |", "| A |", "| C8 |")))]

    assert rows(report) == rows(lab.render("ko"))
