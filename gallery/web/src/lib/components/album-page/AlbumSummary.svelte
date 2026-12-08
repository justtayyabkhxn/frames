<script lang="ts">
  import { getAlbumDateRange } from '#lib/utils/date-time.ts';
  import type { AlbumResponseDto } from '@immich/sdk';
  import { t } from 'svelte-i18n';

  type Props = {
    album: AlbumResponseDto;
  };

  const { album }: Props = $props();
  const startDate = $derived(album.startDate);
</script>

<span class="my-2 flex gap-2 text-[13px] text-muted tabular-nums" data-testid="album-details">
  {#if startDate}
    <span>{getAlbumDateRange(startDate, album.endDate ?? startDate)}</span>
    <span>•</span>
  {/if}
  <span>{$t('items_count', { values: { count: album.assetCount } })}</span>
</span>
