"""Near-duplicate photo groups from the image embeddings."""

import asyncio

import numpy as np
from fastapi import APIRouter, Query

from process.duplicates import group_duplicates
from routes.common import require_ready
from routes.context import state
from store import FAILURE_KIND

router = APIRouter()


@router.get("/v1/duplicates")
async def duplicates(max_distance: float = Query(0.03, gt=0, le=0.2)):
    """Groups of fileids whose image embeddings are within max_distance (cosine)."""

    require_ready()

    ids, vectors = [], []

    async for point in state.store.embedding.all_points(with_payload=["fileid", "kind"], with_vectors=True):
        if point.payload.get("kind") != FAILURE_KIND:
            ids.append(int(point.payload["fileid"]))
            vectors.append(np.asarray(point.vector, dtype=np.float32))

    if not ids:
        return {"groups": []}

    groups = await asyncio.to_thread(group_duplicates, ids, np.array(vectors), max_distance)

    return {"groups": groups}
