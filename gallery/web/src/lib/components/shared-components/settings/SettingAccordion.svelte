<script lang="ts">
  import { accordionManager } from '#lib/managers/accordion-manager.svelte.ts';
  import { Icon } from '@immich/ui';
  import { onDestroy, type Snippet } from 'svelte';
  import { slide } from 'svelte/transition';

  interface Props {
    title: string;
    subtitle?: string;
    key: string;
    isOpen?: boolean;
    autoScrollTo?: boolean;
    icon?: string;
    subtitleSnippet?: Snippet;
    children?: Snippet;
  }

  let {
    title,
    subtitle = '',
    key,
    isOpen = $bindable(false),
    autoScrollTo = false,
    icon = '',
    subtitleSnippet,
    children,
  }: Props = $props();

  let accordionElement: HTMLDivElement | undefined = $state();

  $effect(() => {
    isOpen = accordionManager.isOpen(key);
  });

  const toggleOpen = () => {
    if (isOpen) {
      accordionManager.close(key);
    } else {
      accordionManager.open(key);

      if (autoScrollTo) {
        setTimeout(() => {
          accordionElement?.scrollIntoView({
            behavior: 'smooth',
            block: 'start',
          });
        }, 200);
      }
    }
  };

  onDestroy(() => {
    accordionManager.close(key);
  });
</script>

<div class="mt-3 rounded-lg bg-subtle transition-colors" bind:this={accordionElement}>
  <button
    type="button"
    aria-expanded={isOpen}
    onclick={toggleOpen}
    class="flex min-h-18 w-full place-items-center gap-4 rounded-lg px-4 py-3 text-start transition-colors hover:bg-(--gallery-surface-container-high)/50"
  >
    {#if icon}
      <Icon {icon} class="shrink-0 {isOpen ? 'text-primary' : 'text-muted'}" size="24" aria-hidden />
    {/if}
    <div class="min-w-0 flex-1">
      <h2 class="text-[15px] leading-5 font-semibold text-dark">
        {title}
      </h2>

      {#if subtitleSnippet}{@render subtitleSnippet()}{:else if subtitle}
        <p class="mt-0.5 text-[13px] leading-[18px] text-muted">{subtitle}</p>
      {/if}
    </div>

    <svg
      class="shrink-0 text-muted"
      width="20"
      height="20"
      fill="none"
      stroke-linecap="round"
      stroke-linejoin="round"
      stroke-width="2"
      viewBox="0 0 24 24"
      stroke="currentColor"
      aria-hidden="true"
    >
      <path d="M19 9l-7 7-7-7" />
    </svg>
  </button>

  {#if isOpen}
    <ul
      transition:slide={{ duration: 240 }}
      class="mx-4 border-t border-(--immich-ui-default-border) pt-4 pb-4 [&_.immich-form-input]:bg-light"
    >
      {@render children?.()}
    </ul>
  {/if}
</div>

<style>
  svg {
    transition: transform 160ms cubic-bezier(0.2, 0, 0, 1);
  }

  [aria-expanded='true'] svg {
    transform: rotate(0.5turn);
  }

  @media (prefers-reduced-motion: reduce) {
    svg {
      transition: none;
    }
  }
</style>
