<script lang="ts">
  import { sidebarModeStore } from '#lib/stores/sidebar-mode.svelte.ts';
  // @immich/ui re-exports its types (dist/index.d.ts: `export * from './types.js'`),
  // so IconLike / IconProps come from the package rather than being redeclared here.
  import { Icon, Link, type IconLike, type IconProps } from '@immich/ui';
  import { mdiChevronDown, mdiChevronRight } from '@mdi/js';
  import type { Snippet } from 'svelte';
  import { t } from 'svelte-i18n';
  import { page } from '$app/state';

  interface Props {
    title: string;
    href: string;
    icon?: IconLike | IconProps;
    activeIcon?: IconLike | IconProps;
    isActive?: () => boolean;
    expanded?: boolean;
    items?: Snippet;
  }

  let { title, href, icon, activeIcon, isActive, expanded = $bindable(false), items }: Props = $props();

  // Rail collapses to icons only; hovering or focusing floats the labels back without
  // touching the grid column, so `collapsed` follows hoverExpanded too.
  const collapsed = $derived(sidebarModeStore.layout === 'rail' && !sidebarModeStore.railExpanded);

  const active = $derived(isActive ? isActive() : page.url.pathname.startsWith(href));

  const asIconProps = (value?: IconLike | IconProps) => {
    if (typeof value === 'string') {
      return { icon: value };
    }
    if (value && 'path' in value) {
      return { icon: value.path };
    }
    return value;
  };

  const iconProps = $derived(asIconProps(icon));
  const activeIconProps = $derived(asIconProps(activeIcon));

  // A 44px pill inset 12px from the panel edge (16px in the rail, where it is a 48px indicator). The icon
  // sits 28px from the panel edge in both states, so rail <-> expanded only animates the pill and label.
  // Padding, not `justify-center`: justify-content cannot be transitioned.
  const linkClass = $derived(
    [
      'group flex h-12 place-items-center gap-4 rounded-full text-sm transition-[padding,margin,width,background-color] delay-100 duration-100',
      collapsed ? 'ms-4 w-12 ps-[0.75rem]' : 'mx-3 w-[calc(100%-1.5rem)] ps-4',
      items && !collapsed ? 'pe-10' : '',
      active ? 'bg-primary-100 font-semibold text-primary-950' : 'font-medium text-dark hover:bg-(--gallery-hover)',
    ]
      .filter(Boolean)
      .join(' '),
  );
</script>

<div>
  <div class="relative flex items-center">
    <!-- Ported from upstream NavbarItem: the sub-tree collapse/expand control. Hidden
         in rail mode - the sub-tree itself is hidden there too (see below), and there is
         nothing to toggle when the label isn't visible. -->
    {#if items && !collapsed}
      <button
        type="button"
        aria-label={expanded ? $t('collapse') : $t('expand')}
        class="absolute inset-e-5 z-1 hidden h-full px-0.5 text-muted hover:text-dark md:block"
        onclick={() => (expanded = !expanded)}
      >
        <Icon
          icon={expanded ? mdiChevronDown : mdiChevronRight}
          size="1.25em"
          class="shrink-0 delay-100 duration-100"
          aria-hidden={true}
        />
      </button>
    {/if}

    <!-- Link, not a raw <a>: it carries @immich/ui's shared link treatment and SvelteKit
         integration, matching what upstream NavbarItem renders. -->
    <Link
      {href}
      underline={false}
      data-active={String(active)}
      data-collapsed={String(collapsed)}
      title={collapsed ? title : undefined}
      aria-current={active ? 'page' : undefined}
      class={linkClass}
    >
      {#if iconProps}
        <Icon
          size="24"
          class="shrink-0 {active ? '' : 'text-muted group-hover:text-dark'}"
          aria-hidden={true}
          {...active && activeIconProps ? activeIconProps : iconProps}
        />
      {/if}
      <!--
        The label stays mounted in rail mode - collapsing it with width/opacity rather than
        unmounting keeps the link's accessible name and makes rail <-> expanded a pure CSS
        transition instead of a component swap needing a cross-fade.
      -->
      <span
        class="truncate transition-all duration-200 motion-reduce:transition-none"
        class:w-0={collapsed}
        class:opacity-0={collapsed}
      >
        {title}
      </span>
    </Link>
  </div>

  <!-- Rendered in the rail too, not just when expanded: the sub-tree's rows are what keep the
       rail and the sidebar on the same vertical rhythm. Dropping them made every row below an
       expanded Spaces/Albums jump on hover. The rows collapse to their own thumbnails - see
       recent-spaces / RecentAlbums - which is how Google Photos' rail shows them. -->
  {#if items && expanded}
    <div>{@render items()}</div>
  {/if}
</div>
