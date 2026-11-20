"""Face indexing: detect, embed, store and incrementally cluster the faces of one image."""

import logging
import secrets
from collections import Counter

import cv2
import numpy as np

from config import config
from process.video import split_frames
from store import FacePoint, face_point_id

log = logging.getLogger("lens.faces")

# Faces smaller than this (in decoded pixels) embed poorly and only add noise to clusters.
MIN_FACE_PX = 32
NEIGHBORS = 20
# Payload marker for faces the user removed from a person; never auto-clustered again.
REJECTED = -1
# Bumped when video face scanning changes: videos are face-scanned again, photos are not.
VIDEO_FACES = 1


def faces_stale(payload: dict) -> bool:
    """True when an image point was not yet face-scanned by the current face model (local mode only)."""

    video = str(payload.get("mimetype", "")).startswith("video/")
    return config.local and (
        payload.get("face_version") != config.face.version or (video and payload.get("video_faces") != VIDEO_FACES)
    )


def same_person(a, b) -> bool:
    return 1 - float(np.dot(a, b)) <= config.face.max_distance


def best_per_person(found: list[tuple[dict, list[float]]]) -> list[tuple[dict, list[float]]]:
    """One face per person across a video's frames: the most confident, largest one."""

    kept = []
    for face, vector in sorted(found, key=lambda fv: -fv[0]["det_score"] * fv[0]["w"] * fv[0]["h"]):
        if not any(same_person(vector, v) for _, v in kept):
            kept.append((face, vector))
    return kept


async def detect(face_model, image) -> list[tuple[dict, list[float]]]:
    bgr = cv2.cvtColor(np.asarray(image), cv2.COLOR_RGB2BGR)
    faces = await face_model.detect_async(bgr)
    faces = [f for f in faces if min(f["w"] * image.width, f["h"] * image.height) >= MIN_FACE_PX]
    return list(zip(faces, await face_model.embed_async(bgr, faces))) if faces else []


def new_cluster_id() -> int:
    """Random positive id below 2**53 so JavaScript clients keep it exact."""

    return secrets.randbelow(2**53 - 2) + 1


def carry(vectors, old: list[tuple]) -> list[int | None]:
    """On re-index, each face keeps the cluster (person, or REJECTED) of its old (vector, cluster): closest first."""

    pairs = sorted(
        ((float(np.dot(v, o)), i, j) for i, v in enumerate(vectors) for j, (o, _) in enumerate(old)),
        reverse=True,
    )
    match = {}

    for sim, i, j in pairs:
        if 1 - sim <= config.face.max_distance and i not in match and j not in match.values():
            match[i] = j

    return [old[match[i]][1] if i in match else None for i in range(len(vectors))]


def pick_cluster(hits: list[dict], point_id: str) -> tuple[int | None, list[str]]:
    """
    Cluster for a new face from its nearest neighbors.

    Join the majority cluster among neighbors within FACE_MAX_DISTANCE; otherwise,
    when enough unclustered neighbors form a dense core (FACE_MIN_FACES), start a
    new cluster with them. Returns (cluster_id or None, other point ids to move).
    """

    near = [h for h in hits if h["id"] != point_id and 1 - h["score"] <= config.face.max_distance]
    clustered = [h["cluster_id"] for h in near if h.get("cluster_id", 0) > 0]

    if clustered:
        return Counter(clustered).most_common(1)[0][0], []

    free = [h["id"] for h in near if "cluster_id" not in h]

    if len(free) + 1 >= config.face.min_faces:
        return new_cluster_id(), free

    return None, []


async def index_faces(face_model, store, fileid, parent_id, metadata, image, video=False) -> int:
    """
    Replace one file's faces and cluster them; returns the number of faces kept.

    A video is a strip of frames (process.video): each frame is scanned, boxes stay relative to the
    whole strip (frame i covers y in [i/n, (i+1)/n]), and each person is kept once.
    """

    if video:
        frames = split_frames(image)
        n = len(frames)
        found = []
        for i, frame in enumerate(frames):
            for face, vector in await detect(face_model, frame):
                found.append(({**face, "y": (i + face["y"]) / n, "h": face["h"] / n}, vector))
        found = best_per_person(found)
    else:
        found = await detect(face_model, image)
    faces, vectors = [f for f, _ in found], [v for _, v in found]
    old = [
        (p.vector, (p.payload or {}).get("cluster_id"))
        async for p in store.faces.scroll_files([fileid], ["cluster_id"], True)
    ]

    points = [
        FacePoint(
            fileid=fileid,
            parent_id=parent_id,
            owner_id=config.nc_user,
            face_idx=idx,
            vector=vector,
            x=face["x"],
            y=face["y"],
            w=face["w"],
            h=face["h"],
            det_score=face["det_score"],
            mtime=metadata.mtime,
            etag=metadata.etag,
            cluster_id=cluster_id,
        )
        for idx, (face, vector, cluster_id) in enumerate(zip(faces, vectors, carry(vectors, old)))
    ]
    await store.faces.replace_many([fileid], points)

    for point in points:
        if point.cluster_id is not None:
            continue
        point_id = face_point_id(point.fileid, point.face_idx)
        hits = await store.faces.search_owner(point.vector, config.nc_user, NEIGHBORS)
        cluster_id, others = pick_cluster(hits, point_id)

        if cluster_id is not None:
            await store.faces.assign_faces([(pid, cluster_id) for pid in [point_id, *others]])

    return len(points)


if __name__ == "__main__":
    near, far = 1 - config.face.max_distance / 2, 1 - config.face.max_distance * 2
    assert pick_cluster([{"id": "a", "score": 1.0}], "a") == (None, [])
    assert pick_cluster([{"id": "b", "score": near, "cluster_id": 7}, {"id": "c", "score": far}], "a") == (7, [])
    assert pick_cluster([{"id": "b", "score": near, "cluster_id": REJECTED}], "a") == (None, [])
    cid, others = pick_cluster([{"id": str(i), "score": near} for i in range(config.face.min_faces - 1)], "a")
    assert 0 < cid < 2**53 and len(others) == config.face.min_faces - 1
    one, other = np.eye(512)[0], np.eye(512)[1]
    box = {"det_score": 0.9, "w": 0.1, "h": 0.1}
    kept = best_per_person([(box, one), ({**box, "w": 0.2}, one), (box, other)])
    assert [f["w"] for f, _ in kept] == [0.2, 0.1]
    assert faces_stale({"face_version": config.face.version, "mimetype": "video/mp4"}) == config.local
    assert not faces_stale({"face_version": config.face.version, "mimetype": "image/jpeg"})
    p, q, x, y = np.eye(4)
    assert carry([q, p], [(p, REJECTED), (q, 4242)]) == [4242, REJECTED]
    assert carry([q, x], [(p, REJECTED), (q, 4242)]) == [4242, None]
    assert carry([0.7 * p + 0.8 * q, 0.6 * p + 0.99 * q], [(p, 1), (q, 2)]) == [1, 2]
    assert carry([0.98 * y + 0.73 * x], [(y, None), (x, REJECTED)]) == [None]
    print("ok")
