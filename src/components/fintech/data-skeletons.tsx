import { Skeleton } from "@/components/ui/skeleton";

export function TransactionListSkeleton({ rows = 3 }: { rows?: number }) {
  return (
    <div className="space-y-3 p-4" aria-label="Loading transactions" role="status">
      {Array.from({ length: rows }, (_, index) => (
        <div
          className="flex items-center justify-between gap-4 border-b border-border pb-3"
          key={index}
        >
          <div className="flex-1 space-y-2">
            <Skeleton className="h-4 w-32" />
            <Skeleton className="h-3 w-24" />
          </div>
          <Skeleton className="h-5 w-16" />
        </div>
      ))}
      <span className="sr-only">Loading transactions…</span>
    </div>
  );
}

export function MetricSkeleton() {
  return <Skeleton className="mt-1 h-6 w-28" aria-label="Loading balance" role="status" />;
}

export function AccountProfileSkeleton() {
  return (
    <div className="account-profile" role="status" aria-label="Loading account">
      <Skeleton className="size-14 shrink-0 rounded-full" />
      <div className="flex-1 space-y-2">
        <Skeleton className="h-5 w-40" />
        <Skeleton className="h-3 w-28" />
      </div>
      <span className="sr-only">Loading account…</span>
    </div>
  );
}
