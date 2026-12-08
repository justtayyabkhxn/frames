import { describe, expect, it } from 'vitest';
import { render } from 'vitest-browser-svelte';
import LoadingSpinner from './LoadingSpinner.svelte';

describe('LoadingSpinner Component', () => {
  const spinner = (container: HTMLElement) => container.querySelector('[data-testid="loading-spinner"]');

  it('is a labelled status for screen readers', async () => {
    const { container } = await render(LoadingSpinner);
    expect(spinner(container)?.getAttribute('role')).toBe('status');
    expect(spinner(container)?.getAttribute('aria-label')).toBe('loading');
  });

  it('applies size classes, medium by default', async () => {
    expect(spinner((await render(LoadingSpinner)).container)?.className).toContain('size-5');
    expect(spinner((await render(LoadingSpinner, { props: { size: 'large' } })).container)?.className).toContain('size-6');
  });

  it('is a spinning ring, not the logo, and keeps custom classes', async () => {
    const { container } = await render(LoadingSpinner, { props: { class: 'custom-spinner' } });
    const el = spinner(container);
    expect(el?.tagName).toBe('SPAN');
    expect(el?.className).toContain('animate-spin');
    expect(el?.className).toContain('custom-spinner');
  });
});
