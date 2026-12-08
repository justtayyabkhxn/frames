<script lang="ts">
  import TreeItems from '#lib/components/shared-components/tree/TreeItems.svelte';
  import { TreeNode } from '#lib/utils/tree-utils.ts';
  import { Icon } from '@immich/ui';
  import { mdiChevronDown, mdiChevronRight } from '@mdi/js';

  interface Props {
    node: TreeNode;
    active: string;
    icons: { default: string; active: string };
    getLink: (path: string) => string;
  }

  let { node, active, icons, getLink }: Props = $props();

  const isTarget = $derived(active === node.path);
  const isActive = $derived(active === node.path || active.startsWith(node.value === '/' ? '/' : `${node.path}/`));
  let isOpen = $derived(isActive);

  const onclick = (event: MouseEvent) => {
    event.preventDefault();
    isOpen = !isOpen;
  };
</script>

<a
  href={getLink(node.path)}
  title={node.value}
  class={`flex h-9 grow place-items-center gap-1 rounded-full ps-2 pe-3 text-sm font-medium transition-colors duration-100 ${isTarget ? 'bg-primary-100 text-primary-950' : 'text-dark hover:bg-subtle'}`}
  data-sveltekit-reset={false}
>
  {#if node.size > 0}
    <button type="button" class="rounded-full" {onclick}>
      <Icon icon={isOpen ? mdiChevronDown : mdiChevronRight} class="text-muted" size="20" />
    </button>
  {/if}
  <div class={node.size === 0 ? 'ms-5' : ''}>
    <Icon
      icon={isActive ? icons.active : icons.default}
      class={isTarget ? 'text-primary-950' : 'text-muted'}
      color={node.color}
      size="20"
    />
  </div>
  <span class="overflow-hidden ps-1 text-nowrap text-ellipsis whitespace-pre">{node.value}</span>
</a>

{#if isOpen}
  <TreeItems tree={node} {icons} {active} {getLink} />
{/if}
