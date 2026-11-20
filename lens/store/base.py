"""Shared Qdrant file operations, compatibility guards, and payload indexes."""

import asyncio
import logging
import sqlite3

from qdrant_client import AsyncQdrantClient, models

from config import config

log = logging.getLogger("lens.store")

# Nextcloud fileids are positive, so id 0 never collides with real points.
META_ID = 0

# Index builds on large collections take a while; the client default (5s) trips.
PAYLOAD_INDEX_TIMEOUT = 120

SYNC_FIELDS = [
    "fileid", "parent_id", "mtime", "etag", "kind", "stage", "retry_at", "face_version", "video_faces", "mimetype",
    "osm_ids",
]
PAGE = 1000


class CompatMismatch(RuntimeError):
    """Stored embedding metadata differs from current config."""


class FileStore:
    """Common file-scoped operations for image, place, and face collections."""

    def __init__(self, client: AsyncQdrantClient, collection: str, dim: int):
        """Bind a collection and its vector dimension."""

        self.client = client
        self.collection = collection
        self.dim = dim

        # Local mode: point ids per file. Embedded Qdrant answers a filter by testing every point.
        self._files: dict[int, set] | None = None

    async def load_files(self):
        """Local mode: index the points by file and make writes cheap; call once the collection exists."""

        if not config.local:
            return

        points, _ = await self.client.scroll(self.collection, limit=2**31, with_payload=["fileid"])
        self._files = {}
        self._track(points)
        relax_durability(self.client, self.collection)

    def _track(self, points):
        """Remember newly written points under their file."""

        if self._files is None:
            return

        for point in points:
            fileid = (point.payload or {}).get("fileid")
            if fileid:
                self._files.setdefault(fileid, set()).add(point.id)

    def _forget(self, fileid: int, point_id):
        """Drop one deleted point from the file index."""

        if self._files is not None:
            self._files.get(fileid, set()).discard(point_id)

    def _points_of(self, fileids) -> list:
        """Point ids of the given files (local mode)."""

        return [point_id for fileid in fileids for point_id in self._files.get(fileid, ())]

    def _selector(self, fileids: list[int]):
        """Every point of the given files: ids in local mode (None when there are none), else a filter."""

        if self._files is None:
            return self._file_filter(fileids)

        return self._points_of(fileids) or None

    def scroll_range(self, start: int, end: int | None):
        """Yield sync payloads in an inclusive fileid range; None includes the tail."""

        if self._files is not None:
            return self._retrieve([f for f in self._files if f >= start and (end is None or f <= end)])

        condition = models.FieldCondition(
            key="fileid",
            range=models.Range(gte=start, lte=end),
        )

        return self._scroll(models.Filter(must=[condition]))

    def scroll_files(self, fileids: list[int], with_payload=SYNC_FIELDS, with_vectors=False):
        """Yield sync payloads for explicit fileids, including every derived point."""

        if self._files is not None:
            return self._retrieve(fileids, with_payload, with_vectors)

        return self._scroll(self._file_filter(fileids), with_payload, with_vectors)

    def all_points(self, with_payload=True, with_vectors=False):
        """Yield every file point (never the metadata sentinel)."""

        if self._files is not None:
            return self._retrieve(list(self._files), with_payload, with_vectors)

        condition = models.FieldCondition(key="fileid", range=models.Range(gte=1))

        return self._scroll(models.Filter(must=[condition]), with_payload, with_vectors)

    async def _retrieve(self, fileids, with_payload=SYNC_FIELDS, with_vectors=False):
        """Local mode: read the points of the given files by id."""

        ids = self._points_of(fileids)

        for i in range(0, len(ids), PAGE):
            if i:
                # Embedded Qdrant answers synchronously: let other requests in between pages.
                await asyncio.sleep(0)

            for point in await self.client.retrieve(
                collection_name=self.collection,
                ids=ids[i : i + PAGE],
                with_payload=with_payload,
                with_vectors=with_vectors,
            ):
                yield point

    async def _scroll(self, filtr: models.Filter, with_payload=SYNC_FIELDS, with_vectors=False):
        """Page through matching points; payloads only unless vectors are asked for."""

        offset = None

        while True:
            points, offset = await self.client.scroll(
                collection_name=self.collection,
                scroll_filter=filtr,
                offset=offset,
                limit=PAGE,
                with_payload=with_payload,
                with_vectors=with_vectors,
            )

            for point in points:
                yield point

            if offset is None:
                break

    async def delete_fileid(self, fileid: int):
        """Remove every embedding for one file, regardless of point ID scheme."""

        return await self._delete_stale([fileid], [])

    async def set_file_payload(self, fileids: list[int], payload: dict):
        """Merge payload fields into every point of the given files."""

        points = self._selector(fileids)

        if points:
            await self.client.set_payload(
                collection_name=self.collection,
                payload=payload,
                points=points,
                wait=True,
            )

    async def update_file_metadata(self, fileid: int, parent_id: int, etag: str):
        """Repair scope and etag without changing vectors or their indexed mtime."""

        await self.set_file_payload([fileid], {"parent_id": parent_id, "etag": etag})

    async def _delete_stale(self, fileids: list[int], keep: list[str]):
        """Remove the files' points except the kept ones; returns the removed ids when known (local mode)."""

        if not fileids:
            return []

        if self._files is not None:
            kept = set(keep)
            gone = [point_id for point_id in self._points_of(fileids) if point_id not in kept]

            if gone:
                await self.client.delete(
                    collection_name=self.collection,
                    points_selector=models.PointIdsList(points=gone),
                    wait=True,
                )

            for fileid in fileids:
                left = self._files.pop(fileid, set()) & kept
                if left:
                    self._files[fileid] = left

            return gone

        filtr = self._file_filter(fileids)

        if keep:
            filtr.must_not = [models.HasIdCondition(has_id=keep)]

        await self.client.delete(
            collection_name=self.collection,
            points_selector=filtr,
            wait=True,
        )

        return None

    @staticmethod
    def _file_filter(fileids: list[int]) -> models.Filter:
        """Match file payloads; the metadata sentinel has no fileid."""

        condition = models.FieldCondition(
            key="fileid",
            match=models.MatchAny(any=fileids),
        )

        return models.Filter(must=[condition])


def relax_durability(client: AsyncQdrantClient, name: str):
    """Embedded Qdrant commits each point on its own; a WAL makes that an append instead of a synced rewrite."""

    try:
        db = client._client.collections[name].storage.storage  # noqa: SLF001
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("PRAGMA synchronous=NORMAL")
    except (AttributeError, KeyError, sqlite3.Error):
        log.warning("could not speed up writes of %s", name, exc_info=True)


async def ensure_collection(client: AsyncQdrantClient, name, dim):
    """Create the cosine collection when absent; return its info."""

    if not await client.collection_exists(name):
        params = models.VectorParams(size=dim, distance=models.Distance.COSINE)
        await client.create_collection(name, vectors_config=params)
        log.info("created collection %s", name)

    return await client.get_collection(name)


async def check_meta(client: AsyncQdrantClient, collection, point_id, expected, dim):
    """Generic meta guard for any collection; stamp if absent, refuse if changed."""

    points = await client.retrieve(collection, ids=[point_id])

    if not points:
        # Unit stub: sentinels need a vector, and all-zero breaks cosine.
        stub = [1.0] + [0.0] * (dim - 1)
        point = models.PointStruct(id=point_id, vector=stub, payload=expected)

        await client.upsert(collection, points=[point])
        log.info("stamped fresh %s#%d: %s", collection, point_id, expected)
        return

    actual = points[0].payload or {}
    mismatched = {}

    for key, want in expected.items():
        if key == "kind":
            continue

        got = actual.get(key) or {}

        for field in set(got) | set(want):
            if got.get(field) != want.get(field):
                mismatched[f"{key}.{field}"] = (got.get(field), want.get(field))

    if actual.get("kind") != expected.get("kind"):
        mismatched["kind"] = (actual.get("kind"), expected.get("kind"))

    if mismatched:
        # Never mix spaces: same dim can still mean incompatible vectors.
        log.error("embedding metadata mismatch in %s: %s", collection, mismatched)
        raise CompatMismatch(f"{collection}: {mismatched}")

    log.info("collection %s compatible: %s", collection, expected)


def require_unnamed_vectors(info, name):
    """Refuse collections with named vectors; all of ours are single-vector."""

    if isinstance(info.config.params.vectors, dict):
        log.error("named vectors in %s, expected a single unnamed space", name)
        raise CompatMismatch(f"{name}: named vectors, expected single unnamed space")


async def ensure_integer_indexes(client: AsyncQdrantClient, name, info, fields):
    """Create missing integer payload indexes; reruns are safe."""

    for field in fields:
        if field not in (info.payload_schema or {}):
            await client.create_payload_index(
                collection_name=name,
                field_name=field,
                field_schema=models.PayloadSchemaType.INTEGER,
                timeout=PAYLOAD_INDEX_TIMEOUT,
            )
            log.info("indexed %s in %s", field, name)


async def ensure_keyword_indexes(client: AsyncQdrantClient, name, info, fields):
    """Create missing keyword payload indexes; reruns are safe."""

    for field in fields:
        if field not in (info.payload_schema or {}):
            await client.create_payload_index(
                collection_name=name,
                field_name=field,
                field_schema=models.PayloadSchemaType.KEYWORD,
                timeout=PAYLOAD_INDEX_TIMEOUT,
            )
            log.info("indexed %s in %s", field, name)
