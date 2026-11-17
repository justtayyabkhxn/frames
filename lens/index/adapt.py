"""Size each index batch and the CPU thread count to the memory and CPU free right now."""

import logging
import os

import psutil
import torch

from config import config

log = logging.getLogger("lens.adapt")

MB = 1024**2
# Working memory one more image in a batch can take (decode, preprocessing, activations), with margin
ITEM_BYTES = 150 * MB

_cpus = os.cpu_count() or 1
_proc = psutil.Process()
_proc.cpu_percent(None)
psutil.cpu_percent(None)
_last = None
_others = 0.5  # smoothed share of CPU used by other apps; starts cautious


def plan() -> int:
    """Batch size for the next index batch; also retunes torch threads to the CPU others leave idle."""

    if not config.adaptive:
        return config.index_batch_size

    spare = psutil.virtual_memory().available - config.mem_reserve_mb * MB
    batch = max(config.index_batch_size, min(config.index_batch_max, int(spare // ITEM_BYTES)))

    # CPU the rest of the system used since the last batch (ours excluded), smoothed so threads move gradually
    global _last, _others
    sample = max(0.0, psutil.cpu_percent(None) - _proc.cpu_percent(None) / _cpus) / 100
    _others = 0.7 * _others + 0.3 * sample
    threads = max(2, min(_cpus - 1, round(_cpus * (1 - _others)) - 1))
    if threads != torch.get_num_threads():
        torch.set_num_threads(threads)

    if (batch, threads) != _last:
        log.info(
            "adapt: batch %d, %d threads (%.1f GB free, other apps using %d%% CPU)",
            batch,
            threads,
            (spare + config.mem_reserve_mb * MB) / 1024**3,
            _others * 100,
        )
        _last = (batch, threads)

    return batch
