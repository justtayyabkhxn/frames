<script lang="ts">
  import Logo from '#lib/components/shared-components/Logo.svelte';
  import { copyToClipboard } from '#lib/utils.ts';
  import { Button, Icon, Link } from '@immich/ui';
  import { mdiAlertCircleOutline, mdiArrowLeft, mdiContentCopy, mdiImageOutline } from '@mdi/js';
  import { t } from 'svelte-i18n';

  interface Props {
    error?: { message: string; code?: string | number; stack?: string } | undefined | null;
  }

  let { error = undefined }: Props = $props();

  const handleCopy = async () => {
    if (!error) {
      return;
    }

    await copyToClipboard(`${error.message} - ${error.code}\n${error.stack}`);
  };
</script>

<div class="flex h-dvh w-dvw flex-col bg-(--gallery-chrome) text-dark">
  <header class="flex h-16 shrink-0 place-items-center px-6">
    <Link href="/photos" aria-label={$t('photos')}>
      <Logo variant="inline" />
    </Link>
  </header>

  <main class="flex flex-1 place-content-center place-items-center overflow-y-auto px-4 pb-16">
    <section class="w-full max-w-140 rounded-3xl bg-light p-6 shadow-(--gallery-float-2) sm:p-8">
      <Icon icon={mdiAlertCircleOutline} size="40" class="text-danger" aria-hidden />
      <h1 class="mt-4 text-2xl font-semibold tracking-[-0.01em]">{$t('error_title')}</h1>
      <p class="mt-2 text-[15px] leading-[22px] break-words text-danger">
        {error?.message}
        {#if error?.code}<span class="text-muted tabular-nums">(HTTP {error.code})</span>{/if}
      </p>

      {#if error?.stack}
        <details class="group mt-6 rounded-lg bg-subtle">
          <summary class="cursor-pointer rounded-lg px-4 py-3 text-sm font-medium text-muted select-none">
            {$t('stacktrace')}
          </summary>
          <pre
            id="stacktrace"
            class="max-h-64 overflow-auto px-4 pb-4 font-[GoogleSansCode,ui-monospace,monospace] text-xs leading-5 whitespace-pre-wrap text-muted">{error.stack}</pre>
        </details>
      {/if}

      <div class="mt-8 flex flex-wrap justify-end gap-2">
        <Button variant="ghost" color="secondary" shape="round" leadingIcon={mdiContentCopy} onclick={handleCopy}>
          {$t('copy_error')}
        </Button>
        <Button
          variant="ghost"
          color="secondary"
          shape="round"
          leadingIcon={mdiArrowLeft}
          onclick={() => history.back()}
        >
          {$t('go_back')}
        </Button>
        <Button shape="round" leadingIcon={mdiImageOutline} href="/photos">
          {$t('photos')}
        </Button>
      </div>
    </section>
  </main>
</div>
