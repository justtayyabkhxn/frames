<script lang="ts">
  import RecentAlbums from '#lib/components/shared-components/side-bar/RecentAlbums.svelte';
  import NavbarGroup from '#lib/components/sidebar/sidebar-nav-group.svelte';
  import NavbarItem from '#lib/components/sidebar/sidebar-nav-item.svelte';
  import Sidebar from '#lib/components/sidebar/sidebar-shell.svelte';
  import BottomInfo from '#lib/gallery/sidebar/SidebarBottomInfo.svelte';
  import { authManager } from '#lib/managers/auth-manager.svelte.ts';
  import { createPreloadedQuery } from '#lib/queries/client.ts';
  import { getUserConfigQuery } from '#lib/queries/config-user.query.ts';
  import { Route } from '#lib/route.ts';
  import { recentAlbumsDropdown } from '#lib/stores/preferences.store.ts';
  import {
    mdiAccount,
    mdiAccountOutline,
    mdiArchiveArrowDown,
    mdiArchiveArrowDownOutline,
    mdiCards,
    mdiCardsOutline,
    mdiClock,
    mdiClockOutline,
    mdiFolder,
    mdiFolderOutline,
    mdiHeart,
    mdiHeartOutline,
    mdiImage,
    mdiImageMultiple,
    mdiImageMultipleOutline,
    mdiImageOutline,
    mdiMagnify,
    mdiMap,
    mdiMapMarker,
    mdiMapMarkerOutline,
    mdiMapOutline,
    mdiTag,
    mdiTagOutline,
    mdiToolbox,
    mdiToolboxOutline,
    mdiTrashCan,
    mdiTrashCanOutline,
  } from '@mdi/js';
  import { t } from 'svelte-i18n';
  import { fly } from 'svelte/transition';

  const query = createPreloadedQuery(getUserConfigQuery);
  const config = $derived(query.data);
</script>

<Sidebar ariaLabel={$t('primary')}>
  <NavbarItem title={$t('photos')} href={Route.photos()} icon={mdiImageOutline} activeIcon={mdiImage} />
  <NavbarItem title={$t('explore')} href={Route.explore()} icon={mdiMagnify} />
  {#if config.map.enabled}
    <NavbarItem title={$t('map')} href={Route.map()} icon={mdiMapOutline} activeIcon={mdiMap} />
  {/if}
  {#if authManager.preferences.memories.enabled && authManager.preferences.memories.sidebarWeb}
    <NavbarItem title={$t('memories')} href={Route.memories()} icon={mdiCardsOutline} activeIcon={mdiCards} />
  {/if}

  <NavbarGroup title={$t('library')} />
  <NavbarItem
    title={$t('albums')}
    href={Route.albums()}
    icon={mdiImageMultipleOutline}
    activeIcon={mdiImageMultiple}
    bind:expanded={$recentAlbumsDropdown}
  >
    {#snippet items()}
      <span in:fly={{ y: -20 }} class="hidden md:block">
        <RecentAlbums />
      </span>
    {/snippet}
  </NavbarItem>
  {#if authManager.preferences.people.enabled && authManager.preferences.people.sidebarWeb}
    <NavbarItem title={$t('people')} href={Route.people()} icon={mdiAccountOutline} activeIcon={mdiAccount} />
  {/if}
  <NavbarItem title={$t('places')} href={Route.places()} icon={mdiMapMarkerOutline} activeIcon={mdiMapMarker} />
  {#if authManager.preferences.tags.enabled && authManager.preferences.tags.sidebarWeb}
    <NavbarItem title={$t('tags')} href={Route.tags()} icon={mdiTagOutline} activeIcon={mdiTag} />
  {/if}
  {#if authManager.preferences.folders.enabled && authManager.preferences.folders.sidebarWeb}
    <NavbarItem title={$t('folders')} href={Route.folders()} icon={mdiFolderOutline} activeIcon={mdiFolder} />
  {/if}
  {#if authManager.preferences.recentlyAdded.sidebarWeb}
    <NavbarItem
      title={$t('recently_added')}
      href={Route.recentlyAdded()}
      icon={mdiClockOutline}
      activeIcon={mdiClock}
    />
  {/if}

  <div class="h-4 shrink-0" aria-hidden="true"></div>
  <NavbarItem title={$t('favorites')} href={Route.favorites()} icon={mdiHeartOutline} activeIcon={mdiHeart} />
  <NavbarItem
    title={$t('archive')}
    href={Route.archive()}
    icon={mdiArchiveArrowDownOutline}
    activeIcon={mdiArchiveArrowDown}
  />
  {#if config.trash.enabled}
    <NavbarItem title={$t('trash')} href={Route.trash()} icon={mdiTrashCanOutline} activeIcon={mdiTrashCan} />
  {/if}

  <div class="mt-auto flex flex-col gap-1 pt-4">
    <NavbarItem title={$t('utilities')} href={Route.utilities()} icon={mdiToolboxOutline} activeIcon={mdiToolbox} />
    <BottomInfo />
  </div>
</Sidebar>
