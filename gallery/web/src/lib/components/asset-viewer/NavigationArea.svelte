<script lang="ts">
  import type { Snippet } from 'svelte';

  interface Props {
    onClick: (e: MouseEvent) => void;
    label: string;
    children?: Snippet;
  }

  let { onClick, label, children }: Props = $props();
</script>

<button
  type="button"
  class="mx-4 my-auto grid size-12 place-items-center rounded-full bg-black/30 text-white opacity-0 transition duration-(--motion-quick) group-hover/viewer:opacity-100 hover:bg-white/20 focus-visible:opacity-100 pointer-coarse:opacity-100"
  aria-label={label}
  onclick={onClick}
>
  {@render children?.()}
</button>
