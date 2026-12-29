import test from 'node:test';
import assert from 'node:assert/strict';
import { isSafeWebhookUrl } from '../supabase/functions/dispatch-moderation-alerts/webhook-url-allowlist.mjs';

const allowedHosts = new Set(['alerts.example.org', 'relay.example.net']);

test('webhook allow-list accepts exact HTTPS hostnames', () => {
  assert.equal(isSafeWebhookUrl('https://alerts.example.org/iskra/safety', allowedHosts), true);
  assert.equal(isSafeWebhookUrl('https://alerts.example.org./iskra/safety', allowedHosts), true);
  assert.equal(isSafeWebhookUrl('https://relay.example.net/hooks/iskra', allowedHosts), true);
});

test('webhook allow-list rejects unapproved hosts and insecure schemes', () => {
  assert.equal(isSafeWebhookUrl('http://alerts.example.org/hook', allowedHosts), false);
  assert.equal(isSafeWebhookUrl('https://alerts.example.org.evil.test/hook', allowedHosts), false);
  assert.equal(isSafeWebhookUrl('https://evil.example.org/hook', allowedHosts), false);
});

test('webhook allow-list rejects IP and local destinations', () => {
  const localHosts = new Set([
    '127.0.0.1',
    'localhost',
    'internal.local',
    'service.localhost',
    '[::1]',
    '2130706433',
  ]);
  assert.equal(isSafeWebhookUrl('https://127.0.0.1/hook', localHosts), false);
  assert.equal(isSafeWebhookUrl('https://127.1/hook', localHosts), false);
  assert.equal(isSafeWebhookUrl('https://2130706433/hook', localHosts), false);
  assert.equal(isSafeWebhookUrl('https://localhost/hook', localHosts), false);
  assert.equal(isSafeWebhookUrl('https://service.localhost/hook', localHosts), false);
  assert.equal(isSafeWebhookUrl('https://internal.local/hook', localHosts), false);
  assert.equal(isSafeWebhookUrl('https://[::1]/hook', localHosts), false);
});

test('webhook allow-list rejects credentials, alternate ports, queries and fragments', () => {
  assert.equal(isSafeWebhookUrl('https://user:pass@alerts.example.org/hook', allowedHosts), false);
  assert.equal(isSafeWebhookUrl('https://alerts.example.org:8443/hook', allowedHosts), false);
  assert.equal(isSafeWebhookUrl('https://alerts.example.org:443/hook', allowedHosts), true);
  assert.equal(isSafeWebhookUrl('https://alerts.example.org/hook?token=secret', allowedHosts), false);
  assert.equal(isSafeWebhookUrl('https://alerts.example.org/hook#fragment', allowedHosts), false);
  assert.equal(isSafeWebhookUrl('not a url', allowedHosts), false);
});
