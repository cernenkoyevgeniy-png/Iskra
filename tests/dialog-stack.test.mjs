import assert from 'node:assert/strict';
import test from 'node:test';
import { isTopDialog, registerDialog } from '../src/lib/dialogStack.mjs';

function harness() {
  const documentRef = {
    activeElement: null,
    body: { style: { overflow: 'auto', paddingRight: '6px' } },
    documentElement: { clientWidth: 980 },
    defaultView: { innerWidth: 1000 },
  };
  const makeElement = (parent = null) => ({
    parent, isConnected: true,
    focus() { documentRef.activeElement = this; },
  });
  const makeDialog = () => {
    const dialog = makeElement();
    dialog.ownerDocument = documentRef;
    dialog.contains = (element) => {
      let node = element;
      while (node) {
        if (node === dialog) return true;
        node = node.parent;
      }
      return false;
    };
    return dialog;
  };
  const outside = makeElement();
  documentRef.activeElement = outside;
  return { documentRef, makeElement, makeDialog, outside };
}

test('nested dialogs own focus in stack order and restore focus to the parent trigger', () => {
  const { documentRef, makeElement, makeDialog, outside } = harness();
  const parent = makeDialog();
  const unregisterParent = registerDialog(parent);
  const trigger = makeElement(parent);
  documentRef.activeElement = trigger;
  const child = makeDialog();
  const unregisterChild = registerDialog(child);

  assert.equal(isTopDialog(parent), false);
  assert.equal(isTopDialog(child), true);
  assert.equal(documentRef.body.style.overflow, 'hidden');
  assert.equal(documentRef.body.style.paddingRight, '20px');

  unregisterChild();
  assert.equal(isTopDialog(parent), true);
  assert.equal(documentRef.activeElement, trigger);
  assert.equal(documentRef.body.style.overflow, 'hidden');

  unregisterParent();
  assert.equal(documentRef.activeElement, outside);
  assert.equal(documentRef.body.style.overflow, 'auto');
  assert.equal(documentRef.body.style.paddingRight, '6px');
});

test('removing a background dialog does not unlock scrolling while a child remains open', () => {
  const { documentRef, makeElement, makeDialog } = harness();
  const parent = makeDialog();
  const unregisterParent = registerDialog(parent);
  const trigger = makeElement(parent);
  documentRef.activeElement = trigger;
  const child = makeDialog();
  const unregisterChild = registerDialog(child);

  unregisterParent();
  assert.equal(isTopDialog(child), true);
  assert.equal(documentRef.body.style.overflow, 'hidden');
  assert.equal(documentRef.activeElement, trigger);
  unregisterChild();
  assert.equal(documentRef.body.style.overflow, 'auto');
});

test('unregistering the same dialog twice is harmless', () => {
  const { documentRef, makeDialog } = harness();
  const dialog = makeDialog();
  const unregister = registerDialog(dialog);
  unregister();
  unregister();
  assert.equal(documentRef.body.style.overflow, 'auto');
  assert.equal(isTopDialog(dialog), false);
});
