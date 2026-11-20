"""Shared model runtime: one inference semaphore across all backends."""

import asyncio

import torch

from config import config

inference_sem = asyncio.Semaphore(1)

# Torch threads for inference (0 = torch's default); index.adapt retunes it. Torch keeps the count per OS thread.
threads = config.torch_num_threads or 0


def with_threads(fn, *args):
    """Run one inference on this worker thread with the current thread count."""

    if threads and torch.get_num_threads() != threads:
        torch.set_num_threads(threads)

    return fn(*args)
