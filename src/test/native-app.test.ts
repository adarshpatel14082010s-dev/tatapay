import { describe, expect, it } from "vitest";

import { getAndroidApkDownloadUrl, isAndroidWebView } from "@/lib/native-app";

describe("isAndroidWebView", () => {
  it("allows an Android WebView user agent", () => {
    expect(
      isAndroidWebView(
        "Mozilla/5.0 (Linux; Android 13; Pixel 7; wv) AppleWebKit/537.36 Version/4.0 Chrome/120.0 Mobile Safari/537.36",
      ),
    ).toBe(true);
  });

  it("does not allow regular Android or desktop browsers", () => {
    expect(
      isAndroidWebView(
        "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36",
      ),
    ).toBe(false);
    expect(isAndroidWebView("Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0")).toBe(false);
  });
});

describe("getAndroidApkDownloadUrl", () => {
  it("accepts a public HTTPS URL", () => {
    expect(getAndroidApkDownloadUrl(" https://downloads.example.com/tatapay.apk ")).toBe(
      "https://downloads.example.com/tatapay.apk",
    );
  });

  it("rejects missing, invalid, and non-HTTPS URLs", () => {
    expect(getAndroidApkDownloadUrl(undefined)).toBeNull();
    expect(getAndroidApkDownloadUrl("not a url")).toBeNull();
    expect(getAndroidApkDownloadUrl("http://downloads.example.com/tatapay.apk")).toBeNull();
  });
});
