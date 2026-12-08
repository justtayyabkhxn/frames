<script lang="ts">
  interface Props {
    filters: string[];
    labels?: string[];
    selected: string;
    label: string;
    onSelect: (selected: string) => void;
  }

  const { filters, selected, label, labels, onSelect }: Props = $props();

  const id = $props.id();
</script>

<fieldset
  class="flex h-full overflow-hidden rounded-full border border-(--gallery-outline) has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary-600"
>
  <legend class="sr-only">{label}</legend>
  {#each filters as filter, index (`${id}-${index}`)}
    <div class="group">
      <input
        type="radio"
        name={id}
        id="{id}-{index}"
        class="peer sr-only"
        value={filter}
        checked={filter === selected}
        onchange={() => onSelect(filter)}
      />
      <label
        for="{id}-{index}"
        class="flex h-full cursor-pointer items-center border-s border-(--gallery-outline) px-4 text-sm font-medium text-dark transition-colors duration-100 group-first-of-type:border-s-0 hover:bg-subtle peer-checked:bg-primary-100 peer-checked:text-primary-950"
      >
        {labels?.[index] ?? filter}
      </label>
    </div>
  {/each}
</fieldset>
