import { createFileRoute } from '@tanstack/react-router'
import { AdminPanel } from '@/components/fintech/admin'

export const Route = createFileRoute('/admin')({
  head: () => ({ meta: [
    { title: 'Admin Control Panel — TataPay' },
    { name: 'description', content: 'TataPay administration workspace for deposit requests, withdrawals and user management.' },
    { property: 'og:title', content: 'Admin Control Panel — TataPay' },
    { property: 'og:description', content: 'Review payments and manage TataPay accounts in the administration workspace.' },
    { property: 'og:type', content: 'website' },
    { name: 'twitter:card', content: 'summary_large_image' },
    { name: 'robots', content: 'noindex, nofollow' },
  ] }),
  component: AdminPanel,
})