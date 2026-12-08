<script lang="ts" module>
  export type Colors = 'light-gray' | 'gray' | 'dark-gray';
</script>

<script lang="ts">
  import type { Snippet } from 'svelte';
  import { tv } from 'tailwind-variants';

  interface Props {
    color: Colors;
    disabled?: boolean;
    children?: Snippet;
    onClick?: () => void;
  }

  let { color, disabled = false, onClick = () => {}, children }: Props = $props();

  const styles = tv({
    base: 'flex size-full flex-col place-content-center place-items-center gap-2 px-6 py-2 text-sm font-medium text-dark transition-colors duration-[90ms] first:rounded-es-lg last:rounded-ee-lg sm:first:rounded-se-lg sm:first:rounded-es-none',
    variants: {
      color: {
        'light-gray': 'bg-(--gallery-surface-container-high)/60',
        gray: 'bg-(--gallery-surface-container-high)/80',
        'dark-gray': 'bg-(--gallery-surface-container-high)',
      },
      disabled: {
        true: 'cursor-not-allowed',
        false: 'hover:bg-primary-100 hover:text-primary-950',
      },
    },
  });
</script>

<button type="button" {disabled} class={styles({ disabled, color })} onclick={onClick}>
  {@render children?.()}
</button>
