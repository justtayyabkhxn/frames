<script lang="ts">
  import type { Snippet } from 'svelte';
  import { tv } from 'tailwind-variants';

  type Props = {
    color: 'success' | 'warning';
    children?: Snippet;
  };

  let { color, children }: Props = $props();

  const styles = tv({
    base: 'w-full rounded-t-lg p-2 text-center text-sm font-medium sm:rounded-se-none',
    variants: {
      color: {
        success: 'bg-(--gallery-success)/15 text-(--gallery-success)',
        warning: 'bg-(--gallery-warning)/15 text-(--gallery-warning)',
      },
    },
  });
</script>

<div class={styles({ color })}>
  {@render children?.()}
</div>
