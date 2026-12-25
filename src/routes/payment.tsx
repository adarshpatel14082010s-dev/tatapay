import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { DepositPage } from '@/components/fintech/deposit'

export const Route = createFileRoute('/payment')({
 head: () => ({ meta: [
  { title: 'Add Money — TataPay' },
  { name: 'description', content: 'Claim a deposit order, pay by UPI, upload proof and earn 4.2% extra.' },
  { property: 'og:title', content: 'Add Money — TataPay' },
  { property: 'og:description', content: 'Claim a deposit order, pay by UPI, upload proof and earn 4.2% extra.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><DepositPage/></AppShell> }
