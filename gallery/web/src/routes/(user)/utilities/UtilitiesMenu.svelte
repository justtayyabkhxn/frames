<script lang="ts">
  import { CleanupRoute } from '#lib/gallery/cleanup/cleanup-route.ts';
  import AppDownloadModal from '#lib/modals/AppDownloadModal.svelte';
  import ObtainiumConfigModal from '#lib/modals/ObtainiumConfigModal.svelte';
  import { Route } from '#lib/route.ts';
  import { Icon, modalManager } from '@immich/ui';
  import {
    mdiBroom,
    mdiCellphoneArrowDownVariant,
    mdiChevronRight,
    mdiContentDuplicate,
    mdiCrosshairsGps,
    mdiImageSizeSelectLarge,
    mdiLinkEdit,
  } from '@mdi/js';
  import { t } from 'svelte-i18n';

  const links = [
    { href: CleanupRoute.utility(), icon: mdiBroom, label: $t('cleanup') },
    { href: Route.duplicatesUtility(), icon: mdiContentDuplicate, label: $t('review_duplicates') },
    { href: Route.largeFileUtility(), icon: mdiImageSizeSelectLarge, label: $t('review_large_files') },
    { href: Route.geolocationUtility(), icon: mdiCrosshairsGps, label: $t('manage_geolocation') },
  ];
</script>

{#snippet row(icon: string, label: string)}
  <Icon {icon} class="shrink-0 text-muted transition-colors group-hover:text-dark" size="24" aria-hidden />
  <span class="flex-1 text-[15px] font-medium">{label}</span>
  <Icon icon={mdiChevronRight} class="shrink-0 text-muted" size="20" aria-hidden />
{/snippet}

<h2 class="mb-2 px-4 text-[15px] font-semibold text-muted">{$t('organize_your_library')}</h2>
<div class="divide-y divide-(--immich-ui-default-border) overflow-hidden rounded-lg bg-subtle text-dark">
  {#each links as link (link.href)}
    <a
      href={link.href}
      class="group flex min-h-14 w-full items-center gap-4 px-4 transition-colors duration-[90ms] hover:bg-(--gallery-surface-container-high)/60"
    >
      {@render row(link.icon, link.label)}
    </a>
  {/each}
</div>

<h2 class="mt-8 mb-2 px-4 text-[15px] font-semibold text-muted">{$t('download')}</h2>
<div class="divide-y divide-(--immich-ui-default-border) overflow-hidden rounded-lg bg-subtle text-dark">
  <button
    type="button"
    onclick={() => modalManager.show(ObtainiumConfigModal, {})}
    class="group flex min-h-14 w-full items-center gap-4 px-4 text-start transition-colors duration-[90ms] hover:bg-(--gallery-surface-container-high)/60"
  >
    {@render row(mdiLinkEdit, $t('obtainium_configurator'))}
  </button>
  <button
    type="button"
    onclick={() => modalManager.show(AppDownloadModal, {})}
    class="group flex min-h-14 w-full items-center gap-4 px-4 text-start transition-colors duration-[90ms] hover:bg-(--gallery-surface-container-high)/60"
  >
    {@render row(mdiCellphoneArrowDownVariant, $t('app_download_links'))}
  </button>
</div>
