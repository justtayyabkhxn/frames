<script lang="ts">
  import Dropdown from '#lib/elements/Dropdown.svelte';
  import SearchBar from '#lib/elements/SearchBar.svelte';
  import { PlacesGroupBy, placesViewSettings } from '#lib/stores/preferences.store.ts';
  import { collapseAllPlacesGroups, expandAllPlacesGroups } from '#lib/utils/places-utils.ts';
  import { IconButton } from '@immich/ui';
  import {
    mdiFolderArrowDownOutline,
    mdiFolderRemoveOutline,
    mdiUnfoldLessHorizontal,
    mdiUnfoldMoreHorizontal,
  } from '@mdi/js';
  import { t } from 'svelte-i18n';
  import { slide } from 'svelte/transition';

  interface Props {
    placesGroups: string[];
    searchQuery: string;
  }

  let { placesGroups, searchQuery = $bindable() }: Props = $props();

  let options = $derived([
    { value: PlacesGroupBy.None, label: $t('group_no') },
    { value: PlacesGroupBy.Country, label: $t('group_country') },
  ]);
</script>

<div class="hidden h-10 md:block xl:w-60 2xl:w-80">
  <SearchBar placeholder={$t('search_places')} bind:name={searchQuery} showLoadingSpinner={false} />
</div>

<Dropdown
  title={$t('group_places_by')}
  options={options.map((option) => option.value)}
  selectedOption={$placesViewSettings.groupBy}
  position="bottom-right"
  onSelect={(value) => ($placesViewSettings.groupBy = value)}
  render={(value) => ({
    title: options.find((option) => option.value === value)?.label ?? '',
    icon: value === PlacesGroupBy.None ? mdiFolderRemoveOutline : mdiFolderArrowDownOutline,
  })}
/>

{#if $placesViewSettings.groupBy !== PlacesGroupBy.None}
  <span transition:slide={{ axis: 'x', duration: 250 }}>
    <!-- Expand Countries Groups -->
    <div class="hidden gap-0 xl:flex">
      <div class="block">
        <IconButton
          onclick={() => expandAllPlacesGroups()}
          variant="ghost"
          color="secondary"
          shape="round"
          icon={mdiUnfoldMoreHorizontal}
          aria-label={$t('expand_all')}
        />
      </div>

      <!-- Collapse Countries Groups -->
      <div class="block">
        <IconButton
          onclick={() => collapseAllPlacesGroups(placesGroups)}
          variant="ghost"
          color="secondary"
          shape="round"
          icon={mdiUnfoldLessHorizontal}
          aria-label={$t('collapse_all')}
        />
      </div>
    </div>
  </span>
{/if}
