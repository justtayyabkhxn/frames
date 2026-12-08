<script lang="ts">
  import { sidebarModeStore } from '#lib/stores/sidebar-mode.svelte.ts';

  interface Props {
    title: string;
  }

  let { title }: Props = $props();

  const collapsed = $derived(sidebarModeStore.layout === 'rail' && !sidebarModeStore.railExpanded);
</script>

{#snippet label()}
  <!-- Starts on the nav icons' 28px line. -->
  <div class="shrink-0 truncate ps-7 pe-3 pt-5 pb-2 text-[15px] leading-5 font-semibold text-muted">{title}</div>
{/snippet}

{#if collapsed}
  <!-- Unreadable at 5rem, so the boundary becomes a rule; the label stays mounted, hidden, to hold
       the group's height so rows below do not jump when the rail expands. -->
  <div class="relative">
    <div class="invisible" aria-hidden="true">{@render label()}</div>
    <hr data-testid="sidebar-group-divider" class="absolute inset-x-0 top-1/2 mx-4" />
  </div>
{:else}
  {@render label()}
{/if}
