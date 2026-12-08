<script lang="ts">
  import { getRecentAlbumsQuery } from '#lib/queries/album.query.ts';
  import { queryClient } from '#lib/queries/client.ts';
  import { Route } from '#lib/route.ts';
  import { sidebarModeStore } from '#lib/stores/sidebar-mode.svelte.ts';
  import { getAssetMediaUrl } from '#lib/utils.ts';
  import { createQuery } from '@tanstack/svelte-query';

  const query = createQuery(getRecentAlbumsQuery, () => queryClient);
  const albums = $derived(query.data ?? []);

  // These rows stay rendered in the rail so it keeps the sidebar's vertical rhythm; collapsed
  // they show only their thumbnail, centred, the way Google Photos' rail does.
  const collapsed = $derived(sidebarModeStore.layout === 'rail' && !sidebarModeStore.railExpanded);
</script>

{#each albums as album (album.id)}
  <a
    href={Route.viewAlbum(album)}
    title={album.albumName}
    class="flex h-9 place-items-center gap-4 rounded-full text-dark transition-[padding,margin,width] delay-100 duration-100 hover:bg-subtle {collapsed
      ? 'ms-4 w-12 ps-3'
      : 'mx-3 w-[calc(100%-1.5rem)] justify-between ps-14 pe-4'}"
  >
    <div class="shrink-0">
      <div
        class="size-6 rounded-sm bg-subtle bg-cover"
        style={album.albumThumbnailAssetId
          ? `background-image:url('${getAssetMediaUrl({ id: album.albumThumbnailAssetId })}')`
          : ''}
      ></div>
    </div>
    <!-- Kept mounted and collapsed to zero width rather than unmounted, so rail <-> expanded
         stays a CSS transition. `grow` has to go with it or the name would still claim width. -->
    <div class="truncate text-sm" class:grow={!collapsed} class:w-0={collapsed} class:opacity-0={collapsed}>
      {album.albumName}
    </div>
  </a>
{/each}
