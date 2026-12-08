<script lang="ts">
  import { TrimManager, trimManager } from '#lib/managers/edit/trim-manager.svelte.ts';
  import { t } from 'svelte-i18n';

  const formatTime = TrimManager.formatTime;

  function parseTime(value: string): number | undefined {
    const match = value.match(/^(\d+):(\d{2})(?:\.(\d))?$/);
    if (!match) {
      return undefined;
    }
    const [, minutes, seconds, tenths] = match;
    return Number(minutes) * 60 + Number(seconds) + (tenths ? Number(tenths) / 10 : 0);
  }

  let inValue = $state('');
  let outValue = $state('');

  // Keep inputs in sync with manager state when not focused
  let inFocused = $state(false);
  let outFocused = $state(false);

  let displayIn = $derived(inFocused ? inValue : formatTime(trimManager.startTime));
  let displayOut = $derived(outFocused ? outValue : formatTime(trimManager.endTime));

  function onInFocus() {
    inValue = formatTime(trimManager.startTime);
    inFocused = true;
  }

  function onOutFocus() {
    outValue = formatTime(trimManager.endTime);
    outFocused = true;
  }

  function onInBlur() {
    inFocused = false;
    const parsed = parseTime(inValue);
    if (parsed !== undefined) {
      trimManager.setStart(parsed);
      trimManager.seekTo(trimManager.startTime);
    }
  }

  function onOutBlur() {
    outFocused = false;
    const parsed = parseTime(outValue);
    if (parsed !== undefined) {
      trimManager.setEnd(parsed);
      trimManager.seekTo(trimManager.endTime);
    }
  }

  function setIn() {
    trimManager.setStart(trimManager.currentTime);
  }

  function setOut() {
    trimManager.setEnd(trimManager.currentTime);
  }
</script>

<div class="mt-3 flex flex-col gap-5 px-4">
  <!-- Trimmed Duration -->
  <div class="flex flex-col gap-1">
    <span class="text-[13px] font-medium text-muted">
      {$t('editor_trim_trimmed_duration')}
    </span>
    <span class="text-2xl font-semibold text-dark tabular-nums">
      {formatTime(trimManager.trimmedDuration)}
    </span>
  </div>

  <!-- In / Out Time Inputs -->
  <div class="flex flex-col gap-2">
    <div class="flex gap-2">
      <div class="flex flex-1 flex-col gap-1">
        <label for="trim-in" class="text-[13px] font-medium text-muted">
          {$t('editor_trim_in')}
        </label>
        <input
          id="trim-in"
          type="text"
          class="rounded-md border border-[var(--gallery-outline)] bg-subtle px-3 py-2 text-sm text-dark tabular-nums transition-colors focus:border-primary"
          value={displayIn}
          onfocus={onInFocus}
          onblur={onInBlur}
          oninput={(e) => (inValue = e.currentTarget.value)}
        />
      </div>
      <div class="flex flex-1 flex-col gap-1">
        <label for="trim-out" class="text-[13px] font-medium text-muted">
          {$t('editor_trim_out')}
        </label>
        <input
          id="trim-out"
          type="text"
          class="rounded-md border border-[var(--gallery-outline)] bg-subtle px-3 py-2 text-sm text-dark tabular-nums transition-colors focus:border-primary"
          value={displayOut}
          onfocus={onOutFocus}
          onblur={onOutBlur}
          oninput={(e) => (outValue = e.currentTarget.value)}
        />
      </div>
    </div>

    <!-- Set In / Set Out buttons -->
    <div class="flex gap-1.5">
      <button
        type="button"
        class="flex h-10 flex-1 cursor-pointer items-center justify-center gap-1.5 rounded-full bg-subtle px-3 text-sm font-medium text-dark transition-colors hover:bg-[var(--gallery-surface-container-high)]"
        onclick={setIn}
      >
        {$t('editor_trim_set_in')}
        <kbd class="rounded-sm bg-light px-1 text-xs text-muted">I</kbd>
      </button>
      <button
        type="button"
        class="flex h-10 flex-1 cursor-pointer items-center justify-center gap-1.5 rounded-full bg-subtle px-3 text-sm font-medium text-dark transition-colors hover:bg-[var(--gallery-surface-container-high)]"
        onclick={setOut}
      >
        {$t('editor_trim_set_out')}
        <kbd class="rounded-sm bg-light px-1 text-xs text-muted">O</kbd>
      </button>
    </div>
  </div>

  <div class="h-px bg-[var(--immich-ui-default-border)]"></div>

  <!-- Original Duration -->
  <div class="flex flex-col gap-1">
    <span class="text-[13px] font-medium text-muted">
      {$t('crop_aspect_ratio_original')}
    </span>
    <span class="text-sm text-muted tabular-nums">
      {formatTime(trimManager.duration)}
    </span>
  </div>

  <!-- Reset button -->
  {#if trimManager.hasChanges}
    <button
      type="button"
      class="cursor-pointer self-start text-sm text-muted transition-colors hover:text-dark"
      onclick={() => trimManager.resetAllChanges()}
    >
      {$t('editor_trim_reset_to_full_duration')}
    </button>
  {/if}
</div>
