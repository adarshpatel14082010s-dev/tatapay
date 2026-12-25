import { createServerFn } from "@tanstack/react-start";

export const getPublicAppSettings = createServerFn({ method: "GET" }).handler(async () => {
  const { loadPublicAppSettings } = await import("./public-settings.server");
  return loadPublicAppSettings();
});
