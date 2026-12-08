<script lang="ts">
  import type { TreeNode } from '#lib/utils/tree-utils.ts';
  import { Icon } from '@immich/ui';

  interface Props {
    items: TreeNode[];
    icon: string;
    onClick: (path: string) => void;
  }

  let { items, icon, onClick }: Props = $props();
</script>

{#if items.length > 0}
  <div class="grid w-full grid-auto-fill-36 gap-3 md:grid-auto-fill-44">
    <!-- eslint-disable-next-line svelte/require-each-key -->
    {#each items as item}
      <button
        class="flex items-center gap-3 rounded-xl border border-(--immich-ui-default-border) px-4 py-3 text-start transition-colors duration-150 hover:bg-(--gallery-hover)"
        onclick={() => onClick(item.value)}
        title={item.value}
        type="button"
      >
        <Icon {icon} class="shrink-0 text-muted" size="24" />
        <p class="min-w-0 flex-1 truncate text-sm font-medium text-dark">
          {item.value}
        </p>
      </button>
    {/each}
  </div>
{/if}
