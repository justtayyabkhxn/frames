<script lang="ts">
  import { Route } from '#lib/route.ts';
  import { placesViewSettings } from '#lib/stores/preferences.store.ts';
  import { getAssetMediaUrl } from '#lib/utils.ts';
  import { isPlacesGroupCollapsed, togglePlacesGroupCollapsing, type PlacesGroup } from '#lib/utils/places-utils.ts';
  import { AssetMediaSize, type AssetResponseDto } from '@immich/sdk';
  import { Icon } from '@immich/ui';
  import { mdiChevronRight } from '@mdi/js';
  import { t } from 'svelte-i18n';

  interface Props {
    places: AssetResponseDto[];
    group?: PlacesGroup | undefined;
  }

  let { places, group = undefined }: Props = $props();

  let isCollapsed = $derived(!!group && isPlacesGroupCollapsed($placesViewSettings, group.id));
  let iconRotation = $derived(isCollapsed ? 'rotate-0' : 'rotate-90');
</script>

{#if group}
  <button
    type="button"
    onclick={() => togglePlacesGroupCollapsing(group.id)}
    class="mt-6 flex w-full items-center gap-1 rounded-xl py-2 pe-2 text-start text-muted transition-colors hover:bg-subtle"
    aria-expanded={!isCollapsed}
  >
    <Icon icon={mdiChevronRight} size="24" class="shrink-0 transition-transform duration-250 {iconRotation}" />
    <span class="text-2xl font-semibold text-dark">{group.name}</span>
    <span class="ms-1.5 text-[13px] tabular-nums">{$t('places_count', { values: { count: places.length } })}</span>
  </button>
{/if}

<div class="mt-3">
  {#if !isCollapsed}
    <div class="grid grid-auto-fill-36 gap-x-4 gap-y-6 md:grid-auto-fill-44">
      {#each places as item (item.id)}
        {const city = item.exifInfo?.city}
        <a
          class="group rounded-lg"
          href={Route.photos({ city: city ?? undefined, country: item.exifInfo?.country ?? undefined })}
          draggable="false"
        >
          <div class="overflow-hidden rounded-lg bg-subtle">
            <img
              src={getAssetMediaUrl({ id: item.id, size: AssetMediaSize.Thumbnail })}
              alt={city}
              class="aspect-square w-full object-cover transition-transform duration-200 group-hover:scale-[1.03] motion-reduce:transition-none"
              loading="lazy"
            />
          </div>
          <p class="mt-2 truncate text-[15px] font-semibold text-dark capitalize">{city}</p>
          {#if item.exifInfo?.country && !group}
            <p class="truncate text-[13px] text-muted">{item.exifInfo.country}</p>
          {/if}
        </a>
      {/each}
    </div>
  {/if}
</div>
