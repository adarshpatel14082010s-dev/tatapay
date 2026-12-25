import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { WithdrawPage } from '@/components/fintech/withdraw'

export const Route = createFileRoute('/withdraw')({
 head: () => ({ meta: [
  { title: 'Withdraw Money — TataPay' },
  { name: 'description', content: 'Select your payment account and review your withdrawal balance.' },
  { property: 'og:title', content: 'Withdraw Money — TataPay' },
  { property: 'og:description', content: 'Select your payment account and review your withdrawal balance.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><WithdrawPage/></AppShell> }
