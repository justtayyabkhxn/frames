<script lang="ts">
  import empty1Url from '#lib/assets/empty-1.svg';

  interface Props {
    onClick?: undefined | ((event: MouseEvent) => unknown);
    text: string;
    fullWidth?: boolean;
    src?: string;
    title?: string;
    class?: string;
  }

  let { onClick = undefined, text, fullWidth = false, src = empty1Url, title, class: className }: Props = $props();

  let width = $derived(fullWidth ? 'w-full' : 'w-full max-w-90');
</script>

<!-- svelte-ignore a11y_no_static_element_interactions -->
<svelte:element
  this={onClick ? 'button' : 'div'}
  type={onClick ? 'button' : undefined}
  onclick={onClick}
  class="{width} {className} flex flex-col place-content-center place-items-center rounded-2xl p-6 text-center transition-colors duration-[90ms] {onClick
    ? 'hover:bg-subtle'
    : ''}"
>
  <img {src} alt="" width="320" draggable="false" class="opacity-70 grayscale dark:opacity-40" />

  {#if title}
    <h2 class="mt-4 text-2xl font-semibold text-dark">{title}</h2>
  {/if}
  <p class="mt-2 text-[15px] leading-[22px] text-muted">{text}</p>
</svelte:element>
