import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { MyPage } from '@/components/fintech/pages'

export const Route = createFileRoute('/my')({
 head: () => ({ meta: [
  { title: 'My Account — TataPay' },
  { name: 'description', content: 'Your TataPay account and preferences.' },
  { property: 'og:title', content: 'My Account — TataPay' },
  { property: 'og:description', content: 'Your TataPay account and preferences.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><MyPage/></AppShell> }
