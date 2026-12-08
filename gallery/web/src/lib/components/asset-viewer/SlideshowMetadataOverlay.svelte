<script lang="ts">
  import { SlideshowMetadataOverlayMode, slideshowStore } from '#lib/stores/slideshow.store.ts';
  import { fromISODateTime, fromISODateTimeUTC } from '#lib/utils/timeline-util.ts';
  import type { AssetResponseDto } from '@immich/sdk';
  import { Text } from '@immich/ui';
  import { DateTime } from 'luxon';

  type Props = {
    asset: AssetResponseDto;
  };

  const { asset }: Props = $props();

  const { slideshowShowMetadataOverlay, slideshowMetadataOverlayMode } = slideshowStore;

  const description = $derived(asset.exifInfo?.description?.trim() || '');

  const dateTime = $derived(
    asset.exifInfo?.timeZone && asset.exifInfo.dateTimeOriginal
      ? fromISODateTime(asset.exifInfo.dateTimeOriginal, asset.exifInfo.timeZone)
      : fromISODateTimeUTC(asset.localDateTime),
  );
  const dateString = $derived(dateTime.toLocaleString(DateTime.DATE_MED_WITH_WEEKDAY));

  const locationString = $derived(
    [asset.exifInfo?.city, asset.exifInfo?.state, asset.exifInfo?.country].filter(Boolean).join(', '),
  );

  const shouldShow = $derived.by(() => {
    if (!$slideshowShowMetadataOverlay) {
      return false;
    }
    if ($slideshowMetadataOverlayMode === SlideshowMetadataOverlayMode.DescriptionOnly) {
      return !!description;
    }
    return !!description || !!dateString || !!locationString;
  });
</script>

{#if shouldShow}
  <div class="absolute inset-x-0 bottom-0 z-10">
    <div class="w-full bg-linear-to-t from-black/70 via-black/55 to-transparent px-8 pt-20 pb-8">
      <div class="flex max-w-3xl flex-col gap-2 text-white">
        {#if description}
          <Text class="text-2xl font-semibold wrap-break-word whitespace-pre-wrap">{description}</Text>
        {/if}
        {#if $slideshowMetadataOverlayMode !== SlideshowMetadataOverlayMode.DescriptionOnly}
          <div class="flex flex-col gap-0.5 text-[15px]">
            {#if dateString}
              <Text>{dateString}</Text>
            {/if}
            {#if locationString}
              <Text>{locationString}</Text>
            {/if}
          </div>
        {/if}
      </div>
    </div>
  </div>
{/if}
