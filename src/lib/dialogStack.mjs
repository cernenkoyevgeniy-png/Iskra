const activeDialogs = [];
let bodyScrollSnapshot = null;

export function isTopDialog(dialog) {
  return activeDialogs.at(-1)?.dialog === dialog;
}

export function registerDialog(dialog) {
  const documentRef = dialog?.ownerDocument;
  if (!documentRef?.body) return () => {};

  const previousActiveElement = documentRef.activeElement;

  if (activeDialogs.length === 0) {
    const view = documentRef.defaultView;
    const scrollbarWidth = view
      ? Math.max(0, view.innerWidth - documentRef.documentElement.clientWidth)
      : 0;
    bodyScrollSnapshot = {
      documentRef,
      overflow: documentRef.body.style.overflow,
      paddingRight: documentRef.body.style.paddingRight,
    };
    documentRef.body.style.overflow = 'hidden';
    if (scrollbarWidth > 0) {
      documentRef.body.style.paddingRight = `${scrollbarWidth}px`;
    }
  }

  const entry = { dialog, previousActiveElement };
  activeDialogs.push(entry);
  let registered = true;

  return () => {
    if (!registered) return;
    registered = false;

    const index = activeDialogs.indexOf(entry);
    if (index < 0) return;
    const wasTopDialog = index === activeDialogs.length - 1;
    activeDialogs.splice(index, 1);

    if (activeDialogs.length === 0 && bodyScrollSnapshot) {
      const { documentRef: lockedDocument, overflow, paddingRight } = bodyScrollSnapshot;
      lockedDocument.body.style.overflow = overflow;
      lockedDocument.body.style.paddingRight = paddingRight;
      bodyScrollSnapshot = null;
    }

    if (!wasTopDialog) return;
    const nextEntry = activeDialogs.at(-1);
    if (nextEntry) {
      const opener = previousActiveElement;
      const focusTarget = opener?.isConnected && nextEntry.dialog.contains(opener)
        ? opener
        : nextEntry.dialog;
      focusTarget?.focus?.();
      return;
    }
    if (previousActiveElement?.isConnected) previousActiveElement.focus?.();
  };
}
