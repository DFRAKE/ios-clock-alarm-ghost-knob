"""Pixel and timing checks using small synthetic regions, without a recording."""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "analysis"))
import measure_switch as m


def test_neutral_white_rejects_green_and_dark():
    samples = np.array([[[205, 205, 205], [204, 204, 204], [210, 255, 210]]], dtype=np.uint8)
    assert m.masks(samples).tolist() == [[True, False, False]]


def test_one_frame_does_not_confirm_a_switch():
    assert m.transitions([0, 0, 1, 0, 0], np.arange(5) / 60) == []


def test_confirmation_needs_adjacent_samples_without_a_gap():
    assert m.transitions([0, 0, 1, 1], [0, .02, .04, .1]) == []
    assert m.transitions([0, 0, 1, 1], [0, .02, .04, .06]) == [(2, 1, 1)]


def test_missing_log_is_explicit(tmp_path):
    assert m.log_geometry(tmp_path / "events.jsonl", {}, [])[3] == ["events.jsonl missing"]
