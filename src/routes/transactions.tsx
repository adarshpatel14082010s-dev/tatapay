import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { TransactionsPage } from '@/components/fintech/pages'

export const Route = createFileRoute('/transactions')({
 head: () => ({ meta: [
  { title: 'Transactions — TataPay' },
  { name: 'description', content: 'Review your deposits and withdrawal history.' },
  { property: 'og:title', content: 'Transactions — TataPay' },
  { property: 'og:description', content: 'Review your deposits and withdrawal history.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><TransactionsPage/></AppShell> }
