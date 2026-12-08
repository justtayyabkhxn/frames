/** The current page's filter panel, surfaced as the tune button beside the top bar's search field. */
class PageFilterManager {
  toggle = $state<(() => void) | undefined>();
  open = $state(false);
  active = $state(false);
}

export const pageFilterManager = new PageFilterManager();
