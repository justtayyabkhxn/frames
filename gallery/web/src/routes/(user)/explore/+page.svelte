<script lang="ts">
  import OnEvents from '#lib/components/OnEvents.svelte';
  import ImageThumbnail from '#lib/components/assets/thumbnail/ImageThumbnail.svelte';
  import PersonIndicator from '#lib/components/faces-page/PersonIndicator.svelte';
  import UserPageLayout from '#lib/components/layouts/UserPageLayout.svelte';
  import MemoryCard from '#lib/components/memories/MemoryCard.svelte';
  import EmptyPlaceholder from '#lib/components/shared-components/EmptyPlaceholder.svelte';
  import SingleGridRow from '#lib/components/shared-components/SingleGridRow.svelte';
  import Portal from '#lib/elements/Portal.svelte';
  import { assetViewerManager } from '#lib/managers/asset-viewer-manager.svelte.ts';
  import { authManager } from '#lib/managers/auth-manager.svelte.ts';
  import { Route } from '#lib/route.ts';
  import { getAssetMediaUrl, memoryLaneTitle } from '#lib/utils.ts';
  import { getGlobalPersonHref, getGlobalPersonThumbnailUrl } from '#lib/utils/global-person-route.ts';
  import { lazyComponent } from '#lib/utils/lazy-component.svelte.ts';
  import { getAltText } from '#lib/utils/thumbnail-util.ts';
  import { toTimelineAsset } from '#lib/utils/timeline-util.ts';
  import { AssetMediaSize, getAssetInfo, type PersonResponseDto, type SearchExploreResponseDto } from '@immich/sdk';
  import { ImageCarousel } from '@immich/ui';
  import { t } from 'svelte-i18n';
  import type { PageData } from './$types';

  interface Props {
    data: PageData;
  }

  let { data }: Props = $props();

  const getFieldItems = (items: SearchExploreResponseDto[], field: string) => {
    const targetField = items.find((item) => item.fieldName === field);
    return targetField?.items || [];
  };

  let places = $derived(getFieldItems(data.explore, 'exifInfo.city'));
  let recents = $derived(
    getFieldItems(data.explore, 'createdAt').sort((a, b) => new Date(b.value).getTime() - new Date(a.value).getTime()),
  );
  let people = $state(data.people.people);
  let memories = $derived(
    data.memories.map((memory) => ({
      id: memory.id,
      title: $memoryLaneTitle(memory),
      href: Route.viewMemory({ id: memory.id, assetId: memory.assets[0].id }),
      alt: $t('memory_lane_title', { values: { title: $getAltText(toTimelineAsset(memory.assets[0])) } }),
      src: getAssetMediaUrl({ id: memory.assets[0].id }),
      type: memory.type,
    })),
  );

  let hasPeople = $derived(data.people.total > 0);

  const onPersonThumbnailReady = ({ id }: { id: string }) => {
    for (const person of people) {
      if (person.id === id) {
        person.updatedAt = new Date().toISOString();
      }
    }
  };

  const onViewAsset = async (id: string) => {
    const asset = await getAssetInfo({ ...authManager.params, id });
    assetViewerManager.setAsset(asset);
  };

  const assetCursor = $derived({
    current: assetViewerManager.asset!,
  });

  const getPersonHref = (person: PersonResponseDto) => getGlobalPersonHref(person, Route.explore());

  const getPersonThumbnail = (person: PersonResponseDto) => getGlobalPersonThumbnailUrl(person);

  // Mounting the viewer through `{#await}` leaves it permanently unreactive on reopen.
  // See lazyComponent().
  const LazyAssetViewer = lazyComponent(() => import('#lib/components/asset-viewer/AssetViewer.svelte'));
</script>

<OnEvents {onPersonThumbnailReady} />

{#snippet header(title: string, href: string)}
  <div class="mb-3 flex items-center justify-between gap-4">
    <h2 class="text-2xl font-semibold text-dark">{title}</h2>
    <a
      {href}
      class="-me-3 rounded-full px-3 py-2 text-sm font-medium text-primary transition-colors duration-100 hover:bg-subtle"
      draggable="false">{$t('view_all')}</a
    >
  </div>
{/snippet}

<UserPageLayout title={data.meta.title}>
  <div class="flex flex-col gap-8 pt-2 pb-8">
    {#if hasPeople}
      <section>
        {@render header($t('people'), Route.people())}
        <SingleGridRow class="grid grid-flow-col grid-auto-fill-24 gap-x-6 md:grid-auto-fill-32">
          {#snippet children({ itemCount })}
            {#each people.slice(0, itemCount) as person (person.id)}
              <a href={getPersonHref(person)} class="rounded-2xl text-center" draggable="false">
                <div class="@container relative">
                  <ImageThumbnail circle url={getPersonThumbnail(person)} altText={person.name} widthStyle="100%" />
                  <PersonIndicator {person} />
                </div>
                <p class="mt-2 truncate text-[15px] font-semibold {person.name ? 'text-dark' : 'text-muted'}">
                  {person.name || $t('add_a_name')}
                </p>
              </a>
            {/each}
          {/snippet}
        </SingleGridRow>
      </section>
    {/if}

    {#if places.length > 0}
      <section>
        {@render header($t('places'), Route.places())}
        <SingleGridRow class="grid grid-flow-col grid-auto-fill-32 gap-x-4 md:grid-auto-fill-40">
          {#snippet children({ itemCount })}
            {#each places.slice(0, itemCount) as item (item.data.id)}
              <a
                class="group rounded-lg"
                href={Route.photos({ city: item.value, country: item.data.exifInfo?.country ?? undefined })}
                draggable="false"
              >
                <div class="overflow-hidden rounded-lg bg-subtle">
                  <img
                    src={getAssetMediaUrl({ id: item.data.id, size: AssetMediaSize.Thumbnail })}
                    alt={item.value}
                    class="aspect-square w-full object-cover transition-transform duration-200 group-hover:scale-[1.03] motion-reduce:transition-none"
                  />
                </div>
                <p class="mt-2 truncate text-[15px] font-semibold text-dark capitalize">{item.value}</p>
                {#if item.data.exifInfo?.country}
                  <p class="truncate text-[13px] text-muted">{item.data.exifInfo.country}</p>
                {/if}
              </a>
            {/each}
          {/snippet}
        </SingleGridRow>
      </section>
    {/if}

    {#if memories.length > 0}
      <section>
        {@render header($t('memories'), Route.memories())}
        <ImageCarousel items={memories} class="mt-0">
          {#snippet child(item)}
            <MemoryCard {item} />
          {/snippet}
        </ImageCarousel>
      </section>
    {/if}

    {#if recents.length > 0}
      <section>
        {@render header($t('recently_added'), Route.recentlyAdded())}
        <div class="flex h-24 max-w-fit flex-wrap gap-0.5 overflow-hidden md:h-42">
          {#each recents as item (item.data.id)}
            <button
              type="button"
              class="relative h-full flex-auto overflow-hidden bg-subtle"
              onclick={() => onViewAsset(item.data.id)}
              draggable="false"
            >
              <img
                src={getAssetMediaUrl({ id: item.data.id, size: AssetMediaSize.Thumbnail })}
                alt={$getAltText(toTimelineAsset(item.data))}
                class="size-full min-w-max object-cover"
              />
            </button>
          {/each}
        </div>
      </section>
    {/if}

    {#if !hasPeople && places.length === 0 && recents.length === 0}
      <EmptyPlaceholder text={$t('no_explore_results_message')} class="mx-auto mt-10" />
    {/if}
  </div>
</UserPageLayout>

{#if assetViewerManager.isViewing}
  {#if LazyAssetViewer.current}
    {const AssetViewer = $derived(LazyAssetViewer.current)}
    <Portal target="body">
      <AssetViewer
        cursor={assetCursor}
        showNavigation={false}
        onClose={() => assetViewerManager.showAssetViewer(false)}
      />
    </Portal>
  {/if}
{/if}
