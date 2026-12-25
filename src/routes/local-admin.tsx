import { createFileRoute } from "@tanstack/react-router";
import { LocalAdminTransactions } from "@/components/fintech/local-admin-transactions";

export const Route = createFileRoute("/local-admin")({
  head: () => ({
    meta: [
      { title: "Local Admin — TataPay" },
      {
        name: "description",
        content: "Read-only TataPay transaction view for local administrators.",
      },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: LocalAdminTransactions,
});
