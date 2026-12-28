import { createFileRoute } from "@tanstack/react-router";
import { AppShell } from "@/components/fintech/shell";
import { SupportPage } from "@/components/fintech/support";

export const Route = createFileRoute("/support")({
  head: () => ({
    meta: [
      { title: "Support — TataPay" },
      {
        name: "description",
        content:
          "Contact TataPay support, report deposit or withdrawal issues, and browse help information.",
      },
      { property: "og:title", content: "Support — TataPay" },
      {
        property: "og:description",
        content:
          "Contact TataPay support, report deposit or withdrawal issues, and browse help information.",
      },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary_large_image" },
    ],
  }),
  component: Page,
});

function Page() {
  return (
    <AppShell>
      <SupportPage />
    </AppShell>
  );
}
