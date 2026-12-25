import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { StatisticsPage } from '@/components/fintech/pages'

export const Route = createFileRoute('/statistics')({
 head: () => ({ meta: [
  { title: 'Statistics — TataPay' },
  { name: 'description', content: 'View your TataPay balance and payment activity.' },
  { property: 'og:title', content: 'Statistics — TataPay' },
  { property: 'og:description', content: 'View your TataPay balance and payment activity.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><StatisticsPage/></AppShell> }
