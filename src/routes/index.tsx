import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { HomePage } from '@/components/fintech/home'

export const Route = createFileRoute('/')({
 head: () => ({ meta: [
  { title: 'Home — TataPay' },
  { name: 'description', content: 'Manage your deposits, withdrawals and wallet with TataPay.' },
  { property: 'og:title', content: 'Home — TataPay' },
  { property: 'og:description', content: 'Manage your deposits, withdrawals and wallet with TataPay.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><HomePage/></AppShell> }
