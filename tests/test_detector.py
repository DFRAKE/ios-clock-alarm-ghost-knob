import sys
from pathlib import Path

import pandas as pd
import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "analysis"))
sys.path.insert(0, str(ROOT / "tests"))

import detector  # noqa: E402
import synthetic as syn  # noqa: E402


@pytest.fixture(scope="module")
def result(tmp_path_factory):
    d = tmp_path_factory.mktemp("syn")
    src = d / "syn.mp4"
    # 유령 1: 스위치 열, 두 행 사이(정지 구간) 프레임 30~44
    # 유령 2: 헤더 경계(y=140)에 걸쳐 위쪽이 잘린 유령, 스크롤이 끝난 뒤 프레임 100~109
    #        (실제 노브와 겹치지 않는 위치. 겹치면 한 덩어리가 되어 별도 사례가 된다)
    g1 = (30, 44, syn.SWITCH_CX - 12, syn.HEADER_BOTTOM + 60 + syn.PITCH // 2, None)
    g2 = (100, 109, syn.SWITCH_CX + 12, syn.HEADER_BOTTOM + 6, syn.HEADER_BOTTOM)
    syn.make(src, ghosts=[g1, g2])
    p = detector.DetectorParams(device_width_pt=syn.W)
    s = detector.analyze(src, d / "out", p, render=True)
    ev = pd.read_csv(d / "out" / "events.csv")
    blobs = pd.read_csv(d / "out" / "blobs.csv")
    return s, ev, blobs, d


def test_knob_model_learned_from_video(result):
    s, _, _, _ = result
    m = s["knob_model"]
    assert m is not None
    assert abs(m["row_pitch"] - syn.PITCH) <= 1.5
    assert abs(m["x_center"] - syn.SWITCH_CX) <= 14   # ON/OFF 노브 위치가 섞인 최빈 열


def test_two_ghost_events_with_timing(result):
    _, ev, _, _ = result
    assert len(ev) == 2, ev
    e1, e2 = ev.sort_values("start_frame").to_dict("records")
    assert abs(e1["start_frame"] - 30) <= 1 and abs(e1["end_frame"] - 44) <= 1
    assert abs(e2["start_frame"] - 100) <= 1 and abs(e2["end_frame"] - 109) <= 1


def test_clipping_flag(result):
    _, ev, _, _ = result
    e1, e2 = ev.sort_values("start_frame").to_dict("records")
    assert not e1["clipped_any"]
    assert e2["clipped_any"]


def test_no_false_anomaly_outside_ghosts(result):
    _, _, b, _ = result
    a = b[b.kind == "anomaly"]
    outside = a[~(a.frame.between(30, 44) | a.frame.between(100, 109))]
    assert outside.empty, outside[["frame", "cx", "cy", "w", "h", "track_score"]]


def test_annotated_video_written(result):
    _, _, _, d = result
    assert (d / "out" / "annotated.mp4").stat().st_size > 10_000
