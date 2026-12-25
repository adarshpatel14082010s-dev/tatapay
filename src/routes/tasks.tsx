import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { TaskRewardsPage } from '@/components/fintech/task-rewards'

export const Route = createFileRoute('/tasks')({
  head: () => ({
    meta: [
      { title: 'Task Rewards — TataPay' },
      { name: 'description', content: 'View TataPay task categories and reward status.' },
    ],
  }),
  component: Page,
})

function Page() {
  return (
    <AppShell>
      <TaskRewardsPage />
    </AppShell>
  )
}
