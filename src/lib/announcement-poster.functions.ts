import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";

const announcementPosterInput = z
  .object({
    title: z.string().trim().max(120),
    body: z.string().trim().max(2000),
  })
  .refine((value) => value.title.length > 0 || value.body.length > 0, {
    message: "Add an announcement title or message before generating a poster.",
  });

export const generateAnnouncementPoster = createServerFn({ method: "POST" })
  .validator((data) => announcementPosterInput.parse(data))
  .handler(async ({ data }) => {
    const { generateAnnouncementPosterImage } = await import("./announcement-poster.server");
    return generateAnnouncementPosterImage(data);
  });
