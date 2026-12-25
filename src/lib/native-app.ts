export function isAndroidWebView(userAgent: string): boolean {
  return /android/i.test(userAgent) && /(?:^|[;\s])wv(?:[;\s)]|$)/i.test(userAgent);
}

export function getAndroidApkDownloadUrl(value: string | undefined): string | null {
  const candidate = value?.trim();
  if (!candidate) return null;

  try {
    const url = new URL(candidate);
    return url.protocol === "https:" ? url.href : null;
  } catch {
    return null;
  }
}
