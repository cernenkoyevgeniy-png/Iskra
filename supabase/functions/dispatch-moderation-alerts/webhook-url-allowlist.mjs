/**
 * Exact-host allow-list for the moderation alert webhook.
 *
 * The endpoint must be HTTPS, use the default HTTPS port, have no embedded
 * credentials/query/fragment, and match one explicitly approved DNS hostname.
 * Redirects are rejected by the caller. Literal IPs and local names are never
 * accepted, even when accidentally added to the allow-list.
 */
export function isSafeWebhookUrl(value: string, allowedHosts: ReadonlySet<string>): boolean {
  try {
    const url = new URL(value);
    if (
      url.protocol !== 'https:' ||
      url.username ||
      url.password ||
      url.port ||
      url.search ||
      url.hash
    ) return false;

    const host = url.hostname.toLowerCase().replace(/\.$/, '');
    if (
      !host ||
      !host.includes('.') ||
      !allowedHosts.has(host) ||
      host.startsWith('[') ||
      host.includes(':') ||
      /^[0-9.]+$/.test(host) ||
      host === 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local')
    ) return false;

    return true;
  } catch {
    return false;
  }
}
