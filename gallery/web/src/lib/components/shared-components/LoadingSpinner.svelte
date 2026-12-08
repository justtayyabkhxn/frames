<script lang="ts">
  import { t } from 'svelte-i18n';

  interface Props {
    size?: 'tiny' | 'small' | 'medium' | 'large' | 'giant';
    class?: string;
  }

  const sizeClasses: Record<string, string> = {
    tiny: 'size-3 border',
    small: 'size-4 border-2',
    medium: 'size-5 border-2',
    large: 'size-6 border-2',
    giant: 'size-12 border-4',
  };

  let { size = 'medium', class: className }: Props = $props();
</script>

<div>
  <span
    role="status"
    aria-label={$t('loading')}
    class={[
      'inline-block animate-spin rounded-full border-primary border-t-transparent motion-reduce:animate-none',
      sizeClasses[size],
      className,
    ]
      .filter(Boolean)
      .join(' ')}
    data-testid="loading-spinner"
  ></span>
</div>
