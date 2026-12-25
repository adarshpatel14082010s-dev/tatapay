import { createFileRoute } from '@tanstack/react-router'
import { AppShell } from '@/components/fintech/shell'
import { UsdtPage } from '@/components/fintech/usdt'

export const Route = createFileRoute('/usdt')({
 head: () => ({ meta: [
  { title: 'USDT Deposit — TataPay' },
  { name: 'description', content: 'Recharge with USDT on TRC20 or BSC(BEP20) with extra bonus on every deposit.' },
  { property: 'og:title', content: 'USDT Deposit — TataPay' },
  { property: 'og:description', content: 'Recharge with USDT on TRC20 or BSC(BEP20) with extra bonus on every deposit.' },
  { property: 'og:type', content: 'website' },
  { name: 'twitter:card', content: 'summary_large_image' },
 ] }),
 component: Page,
})
function Page() { return <AppShell><UsdtPage/></AppShell> }
