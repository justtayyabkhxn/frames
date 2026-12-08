<script lang="ts">
  import UserPageLayout from '#lib/components/layouts/UserPageLayout.svelte';
  import type { PageData } from './$types';
  import UtilitiesMenu from './UtilitiesMenu.svelte';

  interface Props {
    data: PageData;
  }

  let { data }: Props = $props();
</script>

<UserPageLayout title={data.meta.title}>
  <div class="mx-auto w-full max-w-180 pb-12">
    <div class="mt-4">
      <UtilitiesMenu />
    </div>
  </div>
</UserPageLayout>
