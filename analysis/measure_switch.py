"""Offline screen-recording verification. Inputs are read-only."""
import argparse
import csv
import json
from pathlib import Path
import subprocess

from PIL import Image, ImageDraw
from scipy import ndimage
import numpy as np

ROWS = ('02', '04', '07', '10')
EXPECTED = [('07', 1), ('04', 1), ('07', 0), ('04', 0)]
HEIGHT, WIDTH, X = 192, 276, 1002
GAP = .0501
NEUTRAL = 205


def probe(path):
    data = json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_frames',
        '-show_entries', 'stream=width,height:frame=best_effort_timestamp_time',
        '-of', 'json', str(path)]))
    stream, = data['streams']
    if (stream['width'], stream['height']) != (1290, 2796):
        raise ValueError(f'Expected 1290×2796, got {stream}')
    pts = np.array([float(row['best_effort_timestamp_time']) for row in data['frames']])
    if len(pts) < 2 or not np.isfinite(pts).all():
        raise ValueError('Frame timestamps are missing or invalid')
    return pts


def capture(path, centers):
    graph = '[0:v]settb=1/30,setpts=N,split=4[a][b][c][d];'
    for index, (label, row) in enumerate(zip('abcd', ROWS)):
        top = min(2796 - HEIGHT, max(0, round(centers[row] * 3) - HEIGHT // 2))
        graph += f'[{label}]crop={WIDTH}:{HEIGHT}:{X}:{top}[r{index}];'
    graph += '[r0][r1][r2][r3]vstack=inputs=4[out]'
    args = ['ffmpeg', '-v', 'error', '-nostdin', '-filter_complex_threads', '1',
            '-i', str(path), '-filter_complex', graph, '-map', '[out]',
            '-fps_mode', 'passthrough', '-enc_time_base', '1:30', '-pix_fmt', 'bgr24', '-f', 'rawvideo', '-']
    shape = (4, HEIGHT, WIDTH, 3)
    with subprocess.Popen(args, stdout=subprocess.PIPE) as decoder:
        while chunk := decoder.stdout.read(int(np.prod(shape))):
            yield np.frombuffer(chunk, dtype=np.uint8).reshape(shape)
        if decoder.wait():
            raise ValueError('FFmpeg decode failed')


def masks(im, minimum=NEUTRAL):
    return ((im.min(axis=-1) >= minimum) &
            ((im.max(axis=-1) - im.min(axis=-1)) <= 36))


def blobs(mask):
    result = []
    labels, count = ndimage.label(mask, structure=np.ones((3, 3)))
    areas = np.bincount(labels.ravel())
    for index, region in enumerate(ndimage.find_objects(labels), 1):
        area = int(areas[index])
        if area < 45 or region is None:
            continue
        yy, xx = region
        count_y, count_x = np.nonzero(labels[region] == index)
        w, h = xx.stop - xx.start, yy.stop - yy.start
        result.append(dict(area=area, w=w, h=h, x=xx.start, y=yy.start,
                           cx=round(float(count_x.mean() + xx.start), 2),
                           cy=round(float(count_y.mean() + yy.start), 2),
                           fill=round(area / (w * h), 3)))
    return result


def control(frame, center_x):
    candidates = [b for b in blobs(masks(frame)) if
                  64 <= b['w'] <= 150 and 47 <= b['h'] <= 109 and
                  b['fill'] >= .62 and abs(b['cy'] - HEIGHT / 2) <= 25]
    if len(candidates) != 1:
        return None, None
    thumb = candidates[0]
    return int(thumb['cx'] + X >= center_x * 3), thumb


def transitions(states, pts):
    stable = None
    last = None
    events = []
    for index, (a, b) in enumerate(zip(states, states[1:])):
        if a is None or a != b or not (0 < pts[index + 1] - pts[index] <= GAP):
            continue
        if stable is not None and stable != a:
            events.append((index, last, a))
        stable, last = a, index + 1
    return events


def shape_class(component, thumb_w, thumb_h):
    width = component['w'] / thumb_w
    height = component['h'] / thumb_h
    if (.62 <= width <= 1.4 and .66 <= height <= 1.35 and
            component['fill'] >= .60 and .72 <= component['w'] / component['h'] <= 1.9):
        return 'thumb_candidate'
    if width >= .21 or height >= .24 or component['area'] >= 130:
        return 'review_fragment'
    return 'small'


def evidence(path, pairs):
    board = Image.new('RGB', (640, max(1, len(pairs)) * 136), '#181818')
    draw = ImageDraw.Draw(board)
    for n, (label, tiles) in enumerate(pairs):
        y = n * 136
        draw.text((6, y + 4), label, fill='#eeeeee')
        for i, tile in enumerate(tiles):
            figure = Image.fromarray(tile[:, :, ::-1]).resize((160, 111))
            board.paste(figure, (i * 160, y + 21))
    board.save(path)


def log_geometry(path, centers, expected):
    if not path.exists():
        return {}, {}, None, ['events.jsonl missing']
    logs = [json.loads(line) for line in path.read_text().splitlines() if line.strip()]
    base = next((item for item in logs if item['event'] == 'initial'), None)
    if base is None:
        return {}, {}, None, ['initial missing']
    problems = []
    starts = {}
    for row in ROWS:
        data = base['rows']['qa' + row]
        starts[row] = data
        if data.get('attached') and 'y' in data:
            centers[row] = data['y']
    for row in ('04', '07'):
        if not starts[row].get('attached') or 'x' not in starts[row]:
            problems.append(f'{row} geometry unavailable')
    callbacks = [(str(item['row']).zfill(2), item['new'])
                 for item in logs if item['event'] == 'after']
    if callbacks != expected:
        problems.append(f'Unexpected callbacks: {callbacks}')
    if [item['seq'] for item in logs] != list(range(1, len(logs) + 1)):
        problems.append('Log sequence has omissions or duplicates')
    stable = {}
    for row in ('02', '10'):
        first = starts[row]
        keys = ('x', 'y', 'model', 'attached')
        stable[row] = bool(first.get('attached')) and all(
            all(first.get(key) == item['rows']['qa' + row].get(key) for key in keys)
            for item in logs if item['event'] in ('initial', 'before', 'after', 'settled'))
    return starts, stable, base, problems


def gray_disk(frame, center_x, center_y):
    x, y = round(center_x), round(center_y)
    if x - 12 < 0 or x + 12 > WIDTH or y - 12 < 0 or y + 12 > HEIGHT:
        return None
    pixels = frame[y-12:y+12, x-12:x+12].astype('float32')
    return float((pixels @ np.array([.114, .587, .299])).mean())


def assess(video, prefix, centers, minimum, expected=EXPECTED):
    starts, stable, log_base, problems = log_geometry(video.with_name("events.jsonl"), centers, expected)
    pts = probe(video)
    frames = list(capture(video, centers))
    if len(frames) != len(pts):
        raise ValueError(f'{len(pts)} timestamps but {len(frames)} frames')
    order = np.argsort(pts, kind='stable')
    out_of_order = int(np.sum(np.diff(pts) < 0))
    duplicates = 0
    conflicting_times = set()
    unique = [int(order[0])]
    for frame_index in order[1:]:
        previous = unique[-1]
        if pts[frame_index] == pts[previous]:
            if np.array_equal(frames[frame_index], frames[previous]):
                duplicates += 1
                continue
            conflicting_times.add(float(pts[frame_index]))
        unique.append(int(frame_index))
    pts = pts[unique]
    frames = [frames[i] for i in unique]
    metrics = {}
    events = []
    for row in ('04', '07'):
        k = ROWS.index(row)
        measurements = [control(frame[k], starts.get(row, {}).get("x", 380)) for frame in frames]
        metrics[row] = measurements
        events.extend((first, prev, row, state) for first, prev, state in
                      transitions([item[0] for item in measurements], pts))
    events.sort()
    sequence = [(row, state) for _, _, row, state in events]
    initial_off = all(next((state for state, _ in l if state is not None), None) == 0
                      for l in metrics.values())
    controls_ok = initial_off and sequence == expected
    offsets = {}
    for side in (0, 1):
        values = [thumb['cx'] + X - 3 * starts.get(row, {}).get('x', 380)
                  for row, measurement in metrics.items() for state, thumb in measurement
                  if state == side and thumb is not None]
        if values:
            offsets[side] = float(np.median(values))
    summaries, details, panels = [], [], []
    if controls_ok:
        for event, (first, prev, row, state) in enumerate(events, 1):
            start, end = pts[first] - .05, pts[first] + .5
            control_index = ROWS.index(row)
            old = frames[prev][control_index].astype('int16')
            departure = next((i for i in range(prev + 1, first + 1)
                              if np.count_nonzero(np.max(np.abs(frames[i][control_index] - old),
                                                        axis=-1) >= 30) >= 1200), first)
            before = np.flatnonzero((pts >= pts[departure] - .55) & (pts <= pts[departure] - .15))
            baseline_sparse = len(before) < 3
            if baseline_sparse:
                before = np.flatnonzero((pts >= pts[departure] - 4.0) & (pts < pts[departure]))[-3:]
            window = np.flatnonzero((pts >= min(start, pts[departure])) & (pts <= end))
            coverage = np.flatnonzero((pts >= start - GAP) & (pts <= end + GAP))
            max_gap = (float(np.diff(pts[coverage]).max()) if len(coverage) >= 2 else None)
            conflicted = any(min(start, pts[departure]) <= t <= end for t in conflicting_times)
            complete = (not conflicted and len(before) >= 3 and len(coverage) >= 2 and
                        pts[coverage[0]] <= start and pts[coverage[-1]] >= end and
                        max_gap <= GAP)
            onset_gap = float(pts[departure] - pts[departure - 1])
            thumb = metrics[row][first][1]
            frames_to_show = {int(window[0]), departure, first, int(window[-1])}
            for target in ('02', '10'):
                k = ROWS.index(target)
                if not len(before):
                    summaries.append(dict(event=event, row=row, state=state, target=target,
                                          result='insufficient_baseline'))
                    continue
                normal = np.mean([masks(frames[i][k], minimum) for i in before], axis=0) >= .60
                # Remove persistent bar chrome and the fringe expected from codec noise.
                exclusion = ndimage.binary_dilation(normal, structure=np.ones((3, 3)))
                target_x = starts.get(target, {}).get('x')
                target_x = target_x if target_x is not None else starts.get(row, {}).get('x', 380)
                local_y = centers[target] * 3 - min(2796 - HEIGHT, max(0, round(centers[target] * 3) - HEIGHT // 2))
                core_x = {side: target_x * 3 + delta - X for side, delta in offsets.items()}
                baseline_gray = {}
                for side, x in core_x.items():
                    samples = [gray_disk(frames[i][k], x, local_y) for i in before]
                    if samples and samples[0] is not None:
                        baseline_gray[side] = round(float(np.median(samples)), 2)
                base_pixels = np.median([frames[i][k] for i in before], axis=0).astype('uint8')
                low_white = blobs(masks(base_pixels, 118))
                baseline_thumb = [
                    b for b in low_white if b['w'] >= .54 * thumb['w']
                    and b['h'] >= .34 * thumb['h'] and b['fill'] >= .54
                    and abs(b['cy'] - local_y) <= 65
                    and any(abs(b['cx'] - x) <= 37 for x in core_x.values())
                ]
                y0, y1 = max(0, round(local_y) - 47), min(HEIGHT, round(local_y) + 47)
                blue, green, red = np.moveaxis(base_pixels[y0:y1].astype('int16'), -1, 0)
                green_support = int(((green > 70) & (green - red > 30) & (green - blue > 25)).sum())
                dark = (len(baseline_gray) == 2 and all(value < 120 for value in baseline_gray.values())
                        and not baseline_thumb and green_support < 400)
                counts = dict(thumb_candidate=0, review_fragment=0, gray_hit=0)
                max_area = (-1, first)
                for i in window:
                    white = masks(frames[i][k], minimum)
                    found = []
                    for b in blobs(white & ~exclusion):
                        kind = shape_class(b, thumb['w'], thumb['h'])
                        if kind != 'small':
                            found.append(dict(b, kind=kind))
                    for kind in ('thumb_candidate', 'review_fragment'):
                        counts[kind] += int(any(b['kind'] == kind for b in found))
                    gray = {side: round(gray_disk(frames[i][k], core_x[side], local_y), 2)
                            for side in baseline_gray}
                    gray_hit = any(val >= 200 and val - baseline_gray[side] >= 80
                                   for side, val in gray.items())
                    counts['gray_hit'] += int(gray_hit)
                    max_area = max(max_area, (max((b['area'] for b in found), default=0), int(i)))
                    details.append(dict(event=event, target=target, frame=int(i),
                                        source_frame=unique[i], pts_s=round(float(pts[i]), 6),
                                        relative_ms=round(1000 * (pts[i] - pts[first]), 2),
                                        baseline_white=int(normal.sum()),
                                        new_white=int((white & ~exclusion).sum()),
                                        gray_off=gray.get(0), gray_on=gray.get(1), gray_hit=gray_hit,
                                        components=json.dumps(found)))
                if max_area[0] > 0:
                    frames_to_show.add(max_area[1])
                status = ('candidate_review' if counts['thumb_candidate'] else
                          'fragment_review' if counts['review_fragment'] or counts['gray_hit'] else
                          'geometry_or_dark_baseline_unconfirmed' if not stable.get(target) or not dark else
                          'no_candidate_in_sampled_frames' if complete else
                          'incomplete_coverage')
                summaries.append(dict(event=event, row=row, state=state, target=target,
                                      result=status, first_frame=first,
                                      transition_lower_s=float(pts[departure - 1]),
                                      departure_frame=departure, departure_s=float(pts[departure]),
                                      onset_gap_s=onset_gap,
                                      transition_upper_s=float(pts[first]),
                                      coverage_ok=bool(complete), max_gap_s=max_gap,
                                      conflicting_timestamp_in_window=conflicted,
                                      baseline_frames=len(before), baseline_sparse=baseline_sparse, sample_frames=len(window),
                                      baseline_white=int(normal.sum()), baseline_gray=baseline_gray,
                                      dark=dark, baseline_thumb=baseline_thumb, baseline_green_px=green_support,
                                      geometry_stable=stable.get(target), **counts))
            for i in sorted(frames_to_show | set(before[-1:].tolist())):
                panels.append((f'{event} {row} {state}   frame {i}   {(pts[i]-pts[first])*1000:+.0f} ms',
                               frames[i]))
    else:
        for i in sorted(set([0, len(frames)-1] + [event[0] for event in events])):
            panels.append((f'Control diagnostic   frame {i}', frames[i]))

    prefix.with_suffix('.json').write_text(json.dumps(
        dict(video=video.name, centers_pt=centers, frames=len(frames), minimum=minimum,
             source_out_of_order=out_of_order, duplicate_identical_pts=duplicates,
             conflicting_pts_s=sorted(conflicting_times),
             controls_ok=controls_ok, initial_off=initial_off, sequence=sequence,
             log_problems=problems, log_geometry=starts, stable=stable, positive_offsets_px=offsets,
             metadata=[dict(frame=i, previous_frame=p, row=r, state=s) for i,p,r,s in events],
             result=summaries), indent=2) + '\n')
    if details:
        with prefix.with_suffix('.csv').open('w', newline='') as file:
            writer = csv.DictWriter(file, fieldnames=list(details[0]))
            writer.writeheader()
            writer.writerows(details)
    evidence(prefix.with_suffix('.png'), panels)
    return controls_ok


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('video', type=Path)
    parser.add_argument('output', type=Path, help='New private output directory outside the repository')
    parser.add_argument('--centers', type=float, nargs=4, metavar=('Y02', 'Y04', 'Y07', 'Y10'),
                        default=[110, 313.2, 618, 922.8])
    parser.add_argument('--white', type=int, default=NEUTRAL)
    parser.add_argument('--pilot', action='store_true', help='Expect only the first 07 ON input')
    args = parser.parse_args()
    if not args.video.is_file() or not args.video.with_name('events.jsonl').is_file():
        parser.error('Supply a recording and its adjacent events.jsonl')
    if Path(__file__).resolve().parents[1] in args.output.resolve().parents:
        parser.error('Use a private output directory outside this repository')
    args.output.mkdir(mode=0o700, parents=True, exist_ok=False)
    prefix = args.output / 'measure'
    expected = EXPECTED[:1] if args.pilot else EXPECTED
    raise SystemExit(0 if assess(args.video, prefix, dict(zip(ROWS, args.centers)), args.white, expected) else 2)


if __name__ == '__main__':
    main()
