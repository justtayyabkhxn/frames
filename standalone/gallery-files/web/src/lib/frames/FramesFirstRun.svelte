<!-- Empty library: while Frames is still finding and reading photos, say so with live progress instead of "no photos". -->
<script lang="ts">
  import EmptyPlaceholder from '#lib/components/shared-components/EmptyPlaceholder.svelte';
  import { Button } from '@immich/ui';
  import { mdiRefresh } from '@mdi/js';
  import { onDestroy, onMount } from 'svelte';

  type Props = { text: string };
  type Status = { phase: 'idle' | 'scanning' | 'indexing'; found: number; done: number; total: number; count: number };

  let { text }: Props = $props();

  let status = $state<Status>();
  let timer: ReturnType<typeof setTimeout>;
  let stopped = false;
  // Only offer the photos that arrived while this page was open; an idle library that is empty here is just empty
  let sawWork = $state(false);
  const n = (x = 0) => x.toLocaleString();

  const pct = $derived(status?.total ? Math.min(100, (status.done / status.total) * 100) : 0);

  async function poll() {
    if (stopped) return;
    try {
      const res = await fetch('/api/frames/status');
      if (res.ok) {
        status = await res.json();
        sawWork ||= status!.phase !== 'idle';
      }
    } catch {
      // Frames restarting: try again shortly
    }
    timer = setTimeout(poll, status && status.phase !== 'idle' ? 1000 : 4000);
  }

  onMount(() => void poll());
  onDestroy(() => {
    stopped = true;
    clearTimeout(timer);
  });
</script>

{#if status && sawWork && (status.phase !== 'idle' || status.count > 0)}
  <section class="mx-auto mt-16 w-full max-w-90 text-center" role="status" aria-live="polite">
    <h2 class="text-2xl font-semibold tracking-[-0.01em] text-dark">
      {status.phase === 'idle' ? 'Your photos are ready' : 'Finding your photos'}
    </h2>
    <p class="mt-2 text-[15px] leading-[22px] text-muted">
      {#if status.phase === 'scanning'}
        Looking through your library folder. You can keep using Frames while it works.
      {:else if status.phase === 'indexing'}
        Reading dates, places and previews. Photos appear as soon as they are read.
      {:else}
        {n(status.count)} photos were added to your library.
      {/if}
    </p>

    {#if status.phase !== 'idle'}
      <div
        class="mt-8 h-1.5 overflow-hidden rounded-full bg-(--gallery-surface-container-high)"
        role="progressbar"
        aria-label="Reading photos"
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={status.phase === 'indexing' ? Math.round(pct) : undefined}
      >
        {#if status.phase === 'indexing'}
          <div class="h-full rounded-full bg-primary transition-[width] duration-500" style:width="{pct}%"></div>
        {:else}
          <div class="h-full w-1/3 rounded-full bg-primary motion-safe:animate-pulse"></div>
        {/if}
      </div>
      <p class="mt-3 text-[13px] text-muted tabular-nums">
        {status.phase === 'indexing'
          ? `${n(status.done)} of ${n(status.total)} read`
          : `${n(status.found)} found so far`}
      </p>
    {/if}

    {#if status.count > 0}
      <Button class="mt-8" shape="round" color="primary" leadingIcon={mdiRefresh} onclick={() => location.reload()}>
        Show {n(status.count)} photos
      </Button>
    {/if}
  </section>
{:else}
  <EmptyPlaceholder {text} class="mx-auto mt-10" />
{/if}
