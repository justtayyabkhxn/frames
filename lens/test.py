"""Lens regression checks on embedded Qdrant with fake models; run: tools/python/python.exe lens/test.py"""

import asyncio
import logging
import os
import sys
import tempfile
import warnings
from types import SimpleNamespace

os.environ.update(
    NEXTCLOUD_URL="http://127.0.0.1:9",
    NC_USER="frames",
    NC_TOKEN="t",
    LENS_LOCAL="1",
    QDRANT_PATH="unused",
    EMBEDDING_MODEL_REVISION="x",
    SENTENCE_MODEL_REVISION="x",
    SCHEMA_MODEL_REVISION="x",
    FACE_DET_URL="x",
    FACE_DET_SHA="x",
    FACE_REC_URL="x",
    FACE_REC_SHA="x",
)
sys.dont_write_bytecode = True
logging.disable(logging.CRITICAL)
warnings.filterwarnings("ignore", "Payload indexes")

import numpy as np  # noqa: E402
import torch  # noqa: E402
from PIL import Image  # noqa: E402
from qdrant_client import AsyncQdrantClient  # noqa: E402

from config import config  # noqa: E402
from index import Indexer, IndexQueue, Scanner  # noqa: E402
from index import index as pipeline  # noqa: E402
from index import scan as scanning  # noqa: E402
from index.faces import REJECTED, index_faces  # noqa: E402
from models import SentenceModel, common  # noqa: E402
from nextcloud import FetchResult, FileMetadata, Place, ScanBatch, ScanFile  # noqa: E402
from store import FileMeta, Store, UpsertPoint, face_point_id  # noqa: E402

IMAGE = Image.new("RGB", (1000, 1000))


def unit(*v):
    """L2-normed vector."""

    return (np.array(v, dtype=float) / np.linalg.norm(v)).tolist()


def image(fileid, osm_ids=None):
    """Image point of a photo in folder fileid // 10."""

    meta = FileMeta(w=1, h=1, etag="e", mimetype="image/jpeg", epoch=1, dayid=1, mtime=100)
    vector = unit(1, fileid / 100, 0, 0)

    return UpsertPoint(fileid=fileid, vector=vector, parent_id=fileid // 10, meta=meta, osm_ids=osm_ids)


def scan(fileid, osm_ids=None):
    """Catalog batch that lists one file."""

    file = ScanFile(fileid=fileid, parentid=fileid // 10, mtime=100, etag="e", isvideo=False, osm_ids=osm_ids)

    return ScanBatch(start=1, end=None, done=True, files=[file])


class FaceModel:
    """One face box per given vector."""

    def __init__(self, *vectors):
        self.vectors = list(vectors)

    async def detect_async(self, _):
        return [{"x": 0.2 * i, "y": 0.1, "w": 0.1, "h": 0.1, "det_score": 0.9} for i in range(len(self.vectors))]

    async def embed_async(self, _, faces):
        return self.vectors


class SentenceStub:
    """Same vector for every address."""

    async def embed_passages_async(self, texts):
        return [unit(1, 0, 0, 0)] * len(texts)


async def faces(store):
    """Re-indexing a photo keeps its faces' people and rejections; assigning a face lens removed is skipped."""

    async def clusters(fileid):
        points = [p.payload async for p in store.faces.all_points(["fileid", "face_idx", "cluster_id"])]
        return [p.get("cluster_id") for p in sorted(points, key=lambda p: p["face_idx"]) if p["fileid"] == fileid]

    def meta(mtime):
        return SimpleNamespace(mtime=mtime, etag="e")

    for fileid in (1, 2, 3):
        await index_faces(FaceModel(unit(1, 0.1 * fileid, 0, 0)), store, fileid, 1, meta(100), IMAGE)
    assert (await clusters(1))[0] > 0

    alice, bob = unit(1, 0, 0.1, 0), unit(0, 1, 0, 0.1)
    await index_faces(FaceModel(alice, bob), store, 5, 1, meta(100), IMAGE)
    await store.faces.assign_faces([(face_point_id(5, 0), REJECTED), (face_point_id(5, 1), 4242)])
    await index_faces(FaceModel(unit(0, 1, 0, 0.12), unit(1, 0, 0.12, 0)), store, 5, 1, meta(200), IMAGE)
    assert await clusters(5) == [4242, REJECTED]

    await index_faces(FaceModel(bob), store, 5, 1, meta(300), IMAGE)
    since = store.faces.version
    await store.faces.assign_faces([(face_point_id(5, 0), 77), (face_point_id(5, 1), 77)])
    changed, removed = await store.faces.changes(since - 1)
    assert [p.payload["cluster_id"] for p in changed] == [77] and removed == [face_point_id(5, 1)]


async def search(store):
    """No folder list searches every photo, never the sentinel or failure markers; exclude skips folders."""

    await store.embedding.upsert_many([image(11), image(12), image(21)])
    await store.embedding.record_failure(13, "image")
    stub = [1.0, 0.0, 0.0, 0.0]

    async def hits(folders, exclude=()):
        return sorted(h["fileid"] for h in await store.embedding.search(stub, folders, 10, exclude=exclude))

    assert await hits([]) == await hits([1, 2]) == [11, 12, 21]
    assert await hits([], exclude=[1]) == [21]


async def places(store):
    """A location change that keeps the mtime refreshes places and the image's osm_ids."""

    await store.embedding.upsert_many([image(11, osm_ids=[71])])
    await store.embedding.set_file_payload([11], {"face_version": config.face.version})
    scanner = Scanner(store, IndexQueue(10))
    for osm_ids, depth in ((None, 0), ([71], 0), ([72], 1)):
        await scanner.reconcile(scan(11, osm_ids))
        assert scanner.queue.depth == depth

    rome = [Place(osm_id=72, admin_level=8, name="Rome")]
    meta = FileMetadata(etag="e", mimetype="image/jpeg", epoch=1, dayid=1, places=rome, mtime=100, parent_id=1)
    pipeline.fetch_file = lambda fileid, metadata_only=False: FetchResult(data=b"", metadata=meta)
    await Indexer(None, SentenceStub(), store, done=lambda fileid, ok: None).handle_batch([(11, 1)])
    point = (await store.embedding.client.retrieve(store.embedding.collection, ids=[11]))[0]
    assert point.payload["osm_ids"] == [72]
    assert [p.payload["osm_id"] async for p in store.places.scroll_files([11], ["osm_id"])] == [72]


async def sweep(store):
    """The scan loop removes files the catalog no longer lists; an upload enqueued during the fetch waits a sweep."""

    await store.embedding.upsert_many([image(11), image(12)])
    queue, held, swept = IndexQueue(10), [], asyncio.Event()

    async def fetch():
        held.append(sorted([p.payload["fileid"] async for p in store.embedding.all_points(with_payload=["fileid"])]))
        if len(held) == 1:
            queue.enqueue(13, 1)
        if len(held) == 3:
            swept.set()
        return scan(11)

    async def handle(batch):
        await store.embedding.upsert_many([image(fileid) for fileid, _ in batch])
        for fileid, _ in batch:
            queue.done(fileid, ok=True)

    scanning.fetch_scan_batch, scanning.config = fetch, SimpleNamespace(scan_interval=0)
    tasks = [queue.run(handle), asyncio.create_task(Scanner(store, queue).run())]
    await asyncio.wait_for(swept.wait(), 10)
    for task in tasks:
        task.cancel()
    await asyncio.gather(*tasks, return_exceptions=True)
    assert held == [[11, 12], [11, 13], [11]]


async def worker():
    """A batch that raises fails its files, and the worker goes on with the next one."""

    queue, seen = IndexQueue(10), []

    async def handle(batch):
        seen.append([fileid for fileid, _ in batch])
        if len(seen) == 1:
            raise OSError("database or disk is full")
        for fileid, _ in batch:
            queue.done(fileid, ok=True)

    task = queue.run(handle)
    for fileid in (1, 2):
        queue.enqueue(fileid, 1)
        await asyncio.wait_for(queue.wait_idle(), 5)
    task.cancel()
    assert seen == [[1], [2]] and (queue.failed_total, queue.indexed_total) == (1, 1)


async def threads():
    """Inference runs with the thread count adapt picked, on the pool thread that runs it."""

    model = SentenceModel()
    model.embed_query = lambda _: torch.get_num_threads()
    for n in (3, 2):
        common.threads = n
        assert await model.embed_query_async("x") == n


async def main():
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        for check in (faces, search, places, sweep):
            client = AsyncQdrantClient(path=os.path.join(tmp, check.__name__))
            store = Store(client, embedding_dim=4, sentence_dim=4, face_dim=4)
            for collection in store.collections:
                await collection.ensure_collection()
            await check(store)
            await client.close()
    await worker()
    await threads()
    print("ok")


asyncio.run(main())
