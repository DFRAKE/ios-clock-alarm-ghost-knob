import shutil

import pytest

from analysis import cell_reuse as lab


def test_archived_comparison():
    assert "34 transitions" in lab.check()


def test_signal_is_not_inferred_from_cell_identity():
    rows = [{"fromCell": "1", "toCell": "1", "shape02": "0"},
            {"fromCell": "2", "toCell": "1", "shape02": "3"}]
    assert lab.summarize(rows) == {(True, False): 1, (False, True): 1}


def test_duplicate_transition_rejected():
    row = dict(case="A1", event="1")
    with pytest.raises(ValueError, match="duplicate"):
        lab.index([row, row])


@pytest.mark.parametrize("table", ["observations", "candidates", "timing", "exclusions", "confirm", "control"])
def test_dropped_measurement(tmp_path, table):
    data = tmp_path / "copy"
    shutil.copytree(lab.DATA, data)
    path = data / (table + ".csv")
    rows = path.read_text().splitlines()
    path.write_text("\n".join(rows[:-1]) + "\n")
    with pytest.raises(ValueError):
        lab.check(data)


@pytest.mark.parametrize("table,before,after", [
    ("control", ",23,399.5,", ",22,399.5,"),
    ("confirm", ",95.0,0", ",94.0,0"),
    ("confirm", ",95.0,0", ",95.0,1"),
    ("confirm", "B_extra,ok,reload,1", "B_extra,ok,reload,0"),
])
def test_conflicting_measurement(tmp_path, table, before, after):
    data = tmp_path / "copy"
    shutil.copytree(lab.DATA, data)
    path = data / (table + ".csv")
    contents = path.read_text()
    assert before in contents
    path.write_text(contents.replace(before, after, 1))
    with pytest.raises(ValueError):
        lab.check(data)
