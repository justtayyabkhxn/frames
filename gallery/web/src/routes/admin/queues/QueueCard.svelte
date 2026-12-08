<script lang="ts">
  import { cleanClass } from '#lib';
  import {
    formatSampledJobTypeCount,
    getQueueJobTypeLabel,
    type QueueJobTypeCounts,
  } from '#lib/gallery/utils/queue-jobs.ts';
  import { Route } from '#lib/route.ts';
  import { asQueueItem } from '#lib/services/queue.service.ts';
  import { locale } from '#lib/stores/preferences.store.ts';
  import { transformToTitleCase } from '#lib/utils.ts';
  import { QueueCommand, type QueueCommandDto, type QueueResponseDto } from '@immich/sdk';
  import { Badge, Icon, IconButton, Link } from '@immich/ui';
  import {
    mdiAlertCircle,
    mdiAllInclusive,
    mdiChartLine,
    mdiClose,
    mdiFastForward,
    mdiImageRefreshOutline,
    mdiPause,
    mdiPlay,
    mdiSelectionSearch,
  } from '@mdi/js';
  import { type Component } from 'svelte';
  import { t } from 'svelte-i18n';
  import { SvelteMap } from 'svelte/reactivity';
  import QueueCardBadge from './QueueCardBadge.svelte';
  import QueueCardButton from './QueueCardButton.svelte';

  interface Props {
    queue: QueueResponseDto;
    description?: Component;
    disabled?: boolean;
    allText?: string;
    refreshText?: string;
    missingText: string;
    onCommand: (command: QueueCommandDto) => void;
  }

  let { queue, description, disabled = false, allText, refreshText, missingText, onCommand }: Props = $props();

  const { icon, title, subtitle } = $derived(asQueueItem($t, queue));
  const { statistics } = $derived(queue);
  let waitingCount = $derived(statistics.waiting + statistics.delayed);
  let isIdle = $derived(statistics.active + statistics.waiting === 0 && !queue.isPaused);
  let multipleButtons = $derived(allText || refreshText);
  let jobTypeRows = $derived.by(() => {
    const rows = new SvelteMap<string, Pick<QueueJobTypeCounts, 'active' | 'waiting' | 'delayed' | 'paused'>>();
    for (const jobType of queue.jobTypes ?? []) {
      const label = getQueueJobTypeLabel(jobType.name);
      const row = rows.get(label) ?? { active: 0, waiting: 0, delayed: 0, paused: 0 };
      row.active += jobType.active;
      row.waiting += jobType.waiting;
      row.delayed += jobType.delayed;
      row.paused += jobType.paused;
      rows.set(label, row);
    }

    return [...rows.entries()]
      .map(([label, row]) => ({ label, ...row, pending: row.waiting + row.delayed + row.paused }))
      .filter((row) => row.active + row.pending > 0)
      .sort((a, b) => b.active - a.active || b.pending - a.pending || a.label.localeCompare(b.label));
  });

  let jobTypesSampled = $derived(jobTypeRows.reduce((sum, r) => sum + r.active + r.pending, 0));
  let jobTypesTruncated = $derived(jobTypesSampled < statistics.active + waitingCount);

  const commonClasses = 'flex place-items-center justify-between w-full py-2 sm:py-3 pe-4 ps-5 text-sm font-medium';
  const jobTypeGridClasses = 'grid grid-cols-[minmax(0,1fr)_8rem_5rem] items-center gap-4 px-4 py-2';
</script>

<div class="flex flex-col rounded-xl border border-(--immich-ui-default-border) sm:flex-row">
  <div class="flex w-full flex-col">
    {#if queue.isPaused}
      <QueueCardBadge color="warning">{$t('paused')}</QueueCardBadge>
    {:else if statistics.active > 0}
      <QueueCardBadge color="success">{$t('active')}</QueueCardBadge>
    {/if}
    <div class="flex flex-col gap-2 p-5 sm:p-6">
      <div class="flex items-center gap-2 text-lg font-medium text-dark">
        <Link class="flex items-center gap-2 hover:underline" href={Route.viewQueue(queue)} underline={false}>
          <Icon {icon} size="24" class="hidden shrink-0 text-muted sm:block" />
          <span>{transformToTitleCase(title)}</span>
        </Link>
        <IconButton
          color="primary"
          icon={mdiChartLine}
          aria-label={$t('view_details')}
          size="small"
          variant="ghost"
          href={Route.viewQueue(queue)}
        />
        <div class="flex gap-2">
          {#if statistics.failed > 0}
            <Badge
              onClose={() => onCommand({ command: QueueCommand.ClearFailed, force: false })}
              translations={{ close: $t('clear_message') }}
            >
              {$t('admin.jobs_failed', { values: { jobCount: statistics.failed.toLocaleString($locale) } })}
            </Badge>
          {/if}
          {#if statistics.delayed > 0}
            <Badge>
              {$t('admin.jobs_delayed', { values: { jobCount: statistics.delayed.toLocaleString($locale) } })}
            </Badge>
          {/if}
        </div>
      </div>

      {#if subtitle}
        <div class="text-[13px] whitespace-pre-line text-muted">{subtitle}</div>
      {/if}

      {#if description}
        <div class="text-[13px] text-muted">
          {const SvelteComponent = $derived(description)}
          <SvelteComponent />
        </div>
      {/if}

      <div class="mt-2 flex w-full max-w-md flex-col sm:flex-row">
        <div
          class={cleanClass(
            commonClasses,
            'rounded-t-lg bg-primary-100 text-primary-950 sm:rounded-s-lg sm:rounded-e-none',
          )}
        >
          <p>{$t('active')}</p>
          <p class="text-2xl font-normal tabular-nums">
            {statistics.active.toLocaleString($locale)}
          </p>
        </div>

        <div
          class={cleanClass(
            commonClasses,
            'flex-row-reverse rounded-b-lg bg-subtle text-dark sm:rounded-s-none sm:rounded-e-lg',
          )}
        >
          <p class="text-2xl font-normal tabular-nums">
            {waitingCount.toLocaleString($locale)}
          </p>
          <p>{$t('waiting')}</p>
        </div>
      </div>

      {#if jobTypeRows.length > 0}
        <div
          class="mt-2 flex w-full max-w-xl flex-col divide-y divide-(--immich-ui-default-border) rounded-lg bg-subtle text-sm text-dark"
        >
          <div class={cleanClass(jobTypeGridClasses, 'text-xs font-medium text-muted')}>
            <span>Job type</span>
            <span class="justify-self-end text-end">In progress</span>
            <span class="justify-self-end text-end">Queued</span>
          </div>
          {#each jobTypeRows as row (row.label)}
            <div class={jobTypeGridClasses}>
              <span class="min-w-0 truncate">{row.label}</span>
              <span class="justify-self-end tabular-nums">
                {formatSampledJobTypeCount(row.active, (count) => count.toLocaleString($locale))}
              </span>
              <span class="justify-self-end text-muted tabular-nums">
                {formatSampledJobTypeCount(row.pending, (count) => count.toLocaleString($locale))}
              </span>
            </div>
          {/each}
          {#if jobTypesTruncated}
            <p class="px-4 py-2 text-xs text-muted">
              Sampled from first {jobTypesSampled.toLocaleString($locale)} jobs
            </p>
          {/if}
        </div>
      {/if}
    </div>
  </div>
  <div
    class="flex w-full flex-row border-t border-(--immich-ui-default-border) sm:w-32 sm:flex-col sm:border-s sm:border-t-0"
  >
    {#if disabled}
      <QueueCardButton
        disabled={true}
        color="light-gray"
        onClick={() => onCommand({ command: QueueCommand.Start, force: false })}
      >
        <Icon icon={mdiAlertCircle} size="36" />
        <span>{$t('disabled')}</span>
      </QueueCardButton>
    {/if}

    {#if !disabled && !isIdle}
      {#if waitingCount > 0}
        <QueueCardButton color="gray" onClick={() => onCommand({ command: QueueCommand.Empty, force: false })}>
          <Icon icon={mdiClose} size="24" />
          <span>{$t('clear')}</span>
        </QueueCardButton>
      {/if}
      {#if queue.isPaused}
        <QueueCardButton color="light-gray" onClick={() => onCommand({ command: QueueCommand.Resume, force: false })}>
          <Icon icon={mdiFastForward} size={waitingCount > 0 ? '24' : '48'} />
          <span>{$t('resume')}</span>
        </QueueCardButton>
      {:else}
        <QueueCardButton color="light-gray" onClick={() => onCommand({ command: QueueCommand.Pause, force: false })}>
          <Icon icon={mdiPause} size="24" />
          <span>{$t('pause')}</span>
        </QueueCardButton>
      {/if}
    {/if}

    {#if !disabled && multipleButtons && isIdle}
      {#if allText}
        <QueueCardButton color="dark-gray" onClick={() => onCommand({ command: QueueCommand.Start, force: true })}>
          <Icon icon={mdiAllInclusive} size="24" />
          <span>{allText}</span>
        </QueueCardButton>
      {/if}
      {#if refreshText}
        <QueueCardButton color="gray" onClick={() => onCommand({ command: QueueCommand.Start, force: undefined })}>
          <Icon icon={mdiImageRefreshOutline} size="24" />
          <span>{refreshText}</span>
        </QueueCardButton>
      {/if}
      <QueueCardButton color="light-gray" onClick={() => onCommand({ command: QueueCommand.Start, force: false })}>
        <Icon icon={mdiSelectionSearch} size="24" />
        <span>{missingText}</span>
      </QueueCardButton>
    {/if}

    {#if !disabled && !multipleButtons && isIdle}
      <QueueCardButton color="light-gray" onClick={() => onCommand({ command: QueueCommand.Start, force: false })}>
        <Icon icon={mdiPlay} size="48" />
        <span>{missingText}</span>
      </QueueCardButton>
    {/if}
  </div>
</div>
