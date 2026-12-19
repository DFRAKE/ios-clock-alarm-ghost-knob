"""정답을 아는 합성 영상 생성기(검출기 검증용). 실제 시계 앱 영상이 아니다."""
from __future__ import annotations
import cv2
import numpy as np

W, H, FPS = 430, 932, 30
PITCH = 102           # 행 간격(px). scale 1 이므로 pt 와 같다
KNOB = (27, 27)       # 노브 지름
TRACK = (51, 31)
SWITCH_CX = 370
HEADER_BOTTOM = 140   # 이 위는 고정 헤더(목록이 가려짐)
TABBAR_TOP = 850


def draw_switch(img, cy, on):
    tw, th = TRACK
    x0, y0 = SWITCH_CX - tw // 2, int(cy - th // 2)
    color = (90, 200, 80) if on else (70, 70, 70)
    cv2.rectangle(img, (x0 + th // 2, y0), (x0 + tw - th // 2, y0 + th), color, -1)
    cv2.circle(img, (x0 + th // 2, int(cy)), th // 2, color, -1)
    cv2.circle(img, (x0 + tw - th // 2, int(cy)), th // 2, color, -1)
    kx = x0 + tw - th // 2 if on else x0 + th // 2
    cv2.circle(img, (kx, int(cy)), KNOB[0] // 2, (255, 255, 255), -1)


def make(path, n_frames=180, ghosts=()):
    """ghosts: [(start, end, cx, cy, clip_top_y or None)] 프레임 구간에 트랙 없는 흰 노브를 그린다."""
    vw = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*"mp4v"), FPS, (W, H))
    truth = []
    for f in range(n_frames):
        img = np.zeros((H, W, 3), np.uint8)
        # 0~2초 정지, 2~3초 동안 120px 스크롤, 이후 정지
        t = f / FPS
        offset = 0 if t < 2 else (120 if t > 3 else 120 * (t - 2))
        for i in range(15):
            cy = HEADER_BOTTOM + 60 + i * PITCH - offset
            if HEADER_BOTTOM - 20 < cy < TABBAR_TOP + 20:
                cv2.putText(img, f"07:{i:02d}", (20, int(cy + 15)), cv2.FONT_HERSHEY_SIMPLEX, 1.6, (150, 150, 150), 2)
                draw_switch(img, cy, on=(i % 3 == 0))
        for (s, e, gx, gy, clip) in ghosts:
            if s <= f <= e:
                cv2.circle(img, (gx, gy), KNOB[0] // 2, (255, 255, 255), -1)
                truth.append((f, gx, gy))
        # 고정 헤더·탭바(목록 위를 덮음) + 흰 상태바 글자
        img[:HEADER_BOTTOM] = 0
        img[TABBAR_TOP:] = (25, 25, 25)
        cv2.putText(img, "TIME", (30, 40), cv2.FONT_HERSHEY_SIMPLEX, 0.9, (255, 255, 255), 2)
        for (s, e, gx, gy, clip) in ghosts:   # 헤더 경계에 걸쳐 잘린 유령(헤더 위로 일부만 보임)
            if clip is not None and s <= f <= e:
                pass
        vw.write(img)
    vw.release()
    return truth
