<script lang="ts">
  import { cleanClass } from '#lib';
  import { Icon, LoadingSpinner } from '@immich/ui';
  import { mdiAlertCircleOutline, mdiPauseCircleOutline, mdiPlayCircleOutline } from '@mdi/js';
  import { Duration } from 'luxon';
  import type { ClassValue } from 'svelte/elements';

  interface Props {
    url: string;
    durationInSeconds?: number;
    enablePlayback?: boolean;
    playbackOnIconHover?: boolean;
    showTime?: boolean;
    curve?: boolean;
    playIcon?: string;
    pauseIcon?: string;
    class?: ClassValue;
  }

  let {
    url,
    durationInSeconds = 0,
    enablePlayback = $bindable(false),
    playbackOnIconHover = false,
    showTime = true,
    curve = false,
    playIcon = mdiPlayCircleOutline,
    pauseIcon = mdiPauseCircleOutline,
    class: className,
  }: Props = $props();

  let remainingSeconds = $state(durationInSeconds);
  let loading = $state(true);
  let error = $state(false);
  let player: HTMLVideoElement | undefined = $state();

  $effect(() => {
    if (!enablePlayback) {
      remainingSeconds = durationInSeconds;
      return;
    }
    if (!player) {
      return;
    }
    const video = player;
    return () => {
      video.pause();
      video.removeAttribute('src');
      video.load();
    };
  });
  const onMouseEnter = () => {
    if (playbackOnIconHover) {
      enablePlayback = true;
    }
  };

  const onMouseLeave = () => {
    if (playbackOnIconHover) {
      enablePlayback = false;
    }
  };
</script>

{#if enablePlayback}
  <video
    bind:this={player}
    class={cleanClass('h-full w-full object-cover', className)}
    class:rounded-lg={curve}
    muted
    autoplay
    loop
    src={url}
    onplay={() => {
      loading = false;
      error = false;
    }}
    onerror={() => {
      if (!player?.src) {
        // Do not show error when the URL is empty.
        return;
      }
      error = true;
      loading = false;
    }}
    ontimeupdate={({ currentTarget }) => {
      const remaining = currentTarget.duration - currentTarget.currentTime;
      remainingSeconds = Math.min(Math.ceil(Number.isNaN(remaining) ? Infinity : remaining), durationInSeconds);
    }}
  ></video>
{/if}

<div
  class="@container absolute inset-x-0 bottom-0 flex justify-end p-1.5 text-xs font-medium tracking-[0.02em] text-white"
>
  <div class="flex place-items-center gap-1 rounded-full bg-black/55 px-1.5 py-0.5">
    {#if showTime}
      <span class="hidden ps-0.5 tabular-nums @min-[100px]:inline">
        {#if remainingSeconds < 60}
          {Duration.fromObject({ seconds: remainingSeconds }).toFormat('m:ss')}
        {:else if remainingSeconds < 3600}
          {Duration.fromObject({ seconds: remainingSeconds }).toFormat('mm:ss')}
        {:else}
          {Duration.fromObject({ seconds: remainingSeconds }).toFormat('h:mm:ss')}
        {/if}
      </span>
    {/if}

    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <span class="flex" onmouseenter={onMouseEnter} onmouseleave={onMouseLeave}>
      {#if enablePlayback}
        {#if loading}
          <LoadingSpinner size="tiny" color="secondary" />
        {:else if error}
          <Icon icon={mdiAlertCircleOutline} size="16" class="text-danger-300" />
        {:else}
          <Icon icon={pauseIcon} size="16" />
        {/if}
      {:else}
        <Icon icon={playIcon} size="16" />
      {/if}
    </span>
  </div>
</div>
