<script lang="ts">
  import Thumbnail from '#lib/components/assets/thumbnail/Thumbnail.svelte';
  import { getFileSize } from '#lib/utils/asset-utils.ts';
  import { toTimelineAsset } from '#lib/utils/timeline-util.ts';
  import { type AssetResponseDto } from '@immich/sdk';
  import { t } from 'svelte-i18n';

  interface Props {
    asset: AssetResponseDto;
    onViewAsset: (asset: AssetResponseDto) => void;
  }

  let { asset, onViewAsset }: Props = $props();

  let assetData = $derived(JSON.stringify(asset, null, 2));

  let boxWidth = $state(300);
</script>

<div class="w-full min-w-0" bind:clientWidth={boxWidth} title={assetData}>
  <div class="relative aspect-square w-full overflow-hidden rounded-lg bg-subtle">
    <Thumbnail asset={toTimelineAsset(asset)} readonly onClick={() => onViewAsset(asset)} thumbnailSize={boxWidth} />

    {#if !!asset.libraryId}
      <div class="absolute inset-e-2 bottom-2 rounded-full bg-black/55 px-2 py-0.5 text-xs font-medium text-white">
        {$t('external')}
      </div>
    {/if}
  </div>
  <p class="mt-2 text-[15px] leading-5 font-semibold text-dark tabular-nums">{getFileSize(asset, 1)}</p>
  <p class="truncate text-[13px] leading-[18px] text-muted" title={asset.originalFileName}>
    {asset.originalFileName}
  </p>
</div>
