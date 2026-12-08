<script lang="ts">
  import { Switch } from '@immich/ui';
  import type { Snippet } from 'svelte';
  import { t } from 'svelte-i18n';
  import { quintOut } from 'svelte/easing';
  import { fly } from 'svelte/transition';

  type Props = {
    title: string;
    subtitle?: string;
    checked?: boolean;
    disabled?: boolean;
    isEdited?: boolean;
    onToggle?: (isChecked: boolean) => void;
    children?: Snippet;
  };

  let {
    title,
    subtitle = '',
    checked = $bindable(false),
    disabled = false,
    isEdited = false,
    onToggle = () => {},
    children,
  }: Props = $props();

  const id = $props.id();
  const switchId = `input-${id}`;
  const labelId = `label-${id}`;
  const subtitleId = $derived(subtitle ? `${id}-subtitle` : undefined);
</script>

<div class="flex place-items-center justify-between">
  <div class="me-2">
    <div class="flex h-6.5 place-items-center gap-1">
      <label id={labelId} class="text-[15px] font-semibold text-dark" for={switchId}>
        {title}
      </label>
      {#if isEdited}
        <div
          transition:fly={{ x: 10, duration: 200, easing: quintOut }}
          class="rounded-full bg-(--gallery-warning)/15 px-2 text-xs font-medium text-(--gallery-warning)"
        >
          {$t('unsaved_change')}
        </div>
      {/if}
    </div>

    {#if subtitle}
      <p id={subtitleId} class="text-[13px] text-muted">{subtitle}</p>
    {/if}
    {@render children?.()}
  </div>

  <Switch
    {id}
    bind:checked
    {disabled}
    onCheckedChange={onToggle}
    aria-labelledby={labelId}
    aria-describedby={subtitleId}
  />
</div>
