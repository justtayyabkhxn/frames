<script lang="ts">
  import { cleanClass } from '#lib';
  import { MemoryType } from '@immich/sdk';
  import { Icon, type CarouselImageItem } from '@immich/ui';
  import { mdiCakeVariant, mdiHeart } from '@mdi/js';
  import BirthdayConfetti from './BirthdayConfetti.svelte';

  type Props = {
    item: MemoryCardItem;
    class?: string;
  };

  type MemoryCardItem = CarouselImageItem & { isSaved?: boolean; type?: MemoryType; subtitle?: string };

  const { item, class: className = '' }: Props = $props();

  const isBirthday = $derived(item.type === MemoryType.Birthday);

  let confettiCount = $state(0);

  const [flamePath, bottomLayerPath, topLayerPath] = mdiCakeVariant.split(/(?=M)/, 3);
</script>

<a
  class={cleanClass(
    'group relative me-2 inline-block aspect-8/11 h-55 overflow-hidden rounded-xl bg-subtle last:me-0 max-md:h-44 md:me-3',
    className,
  )}
  href={item.href}
  data-motion-memory
  onmouseenter={() => isBirthday && confettiCount++}
  data-testid="memory-card"
>
  <img
    class="size-full object-cover transition-transform duration-(--motion-base) ease-(--ease-standard) group-hover:scale-[1.03] motion-reduce:transition-none"
    src={item.src}
    alt={item.alt ?? item.title}
    draggable="false"
  />
  {#if item.isSaved}
    <div class="absolute inset-s-2 top-2 p-1">
      <Icon data-testid="favorite-icon" icon={mdiHeart} size="24" class="text-white drop-shadow-sm" />
    </div>
  {/if}
  <div
    class="absolute inset-s-0 top-0 size-full bg-linear-to-t from-black/60 via-black/15 via-35% to-transparent to-60%"
  ></div>
  <!-- Gallery: a wrapper so a subtitle can stack under the title. The rule engine emits rule-aware subtitles (e.g.
       recent-trip's "12 photos over 3 days"); upstream's card renders the title only. Only the memories index passes
       one. -->
  <div class="absolute inset-s-3 inset-e-3 bottom-3">
    <p
      class="flex items-center gap-2 text-lg leading-6 font-semibold whitespace-normal text-white max-md:text-[15px] max-md:leading-5"
    >
      {#if isBirthday}
        <span class="relative">
          <Icon icon={bottomLayerPath} size="1.25em" class="block transition-colors group-hover:text-logo-blue" />
          <Icon
            icon={topLayerPath}
            size="1.25em"
            class="absolute inset-0 transition-colors group-hover:text-logo-pink"
          />
          <span class="flame absolute inset-0">
            <Icon
              icon={flamePath}
              size="1.25em"
              class="block transition-[color,filter] group-hover:text-logo-yellow group-hover:drop-shadow-[0_0_4px_var(--color-logo-yellow)]"
            />
          </span>
          {#key confettiCount}
            {#if confettiCount > 0}
              <span class="absolute inset-s-1/2 top-1/2">
                <BirthdayConfetti
                  amount={40}
                  x={[-0.25, 1]}
                  y={[0.25, 0.9]}
                  size={8}
                  duration={1500}
                  fallDistance="50px"
                />
              </span>
            {/if}
          {/key}
        </span>
        <span class="min-w-0 wrap-break-word">{item.title}</span>
      {:else}
        {item.title}
      {/if}
    </p>
    {#if item.subtitle}
      <p class="mt-0.5 text-[13px] text-white/85 max-md:text-xs">
        {item.subtitle}
      </p>
    {/if}
  </div>
</a>

<style>
  .flame {
    transform-origin: 50% 25%;
  }

  @media (prefers-reduced-motion: no-preference) {
    a:hover .flame {
      animation: flicker 150ms ease-in-out infinite alternate;
    }
  }

  @keyframes flicker {
    to {
      transform: scale(0.9, 1.1);
    }
  }
</style>
