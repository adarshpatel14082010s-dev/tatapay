import { Link } from "@tanstack/react-router";
import { ArrowLeft, ArrowUpRight, CircleHelp, Instagram, Send } from "lucide-react";
import { usePlatformSettings } from "@/hooks/use-platform-settings";
import {
  INSTAGRAM_ANNOUNCEMENTS_URL,
  PREVIOUS_TELEGRAM_SUPPORT_URL,
  TELEGRAM_SUPPORT_URL,
} from "@/lib/support";

export function SupportPage() {
  const { settings, error } = usePlatformSettings();
  const faqs = settings?.faqs.filter((faq) => faq.question.trim() && faq.answer.trim()) ?? [];

  return (
    <>
      <header className="support-page-header">
        <Link to="/" className="support-back" aria-label="Back to TataPay">
          <ArrowLeft size={22} />
        </Link>
        <h1>Service</h1>
        <span aria-hidden="true" />
      </header>

      <section className="support-contact-list" aria-label="Support contacts">
        <a
          className="support-contact-card"
          href={TELEGRAM_SUPPORT_URL}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span className="support-contact-icon">
            <Send size={25} />
          </span>
          <span className="support-contact-copy">
            <strong>TataPay Online Customer Support</strong>
            <span>Telegram Online Customer Service</span>
          </span>
          <span className="support-contact-action">
            Contact
            <ArrowUpRight size={16} />
          </span>
        </a>
        <a
          className="support-contact-card"
          href={PREVIOUS_TELEGRAM_SUPPORT_URL}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span className="support-contact-icon">
            <Send size={25} />
          </span>
          <span className="support-contact-copy">
            <strong>TataPay Customer Support</strong>
            <span>Telegram Customer Service</span>
          </span>
          <span className="support-contact-action">
            Contact
            <ArrowUpRight size={16} />
          </span>
        </a>
        <a
          className="support-contact-card"
          href={INSTAGRAM_ANNOUNCEMENTS_URL}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span className="support-contact-icon">
            <Instagram size={25} />
          </span>
          <span className="support-contact-copy">
            <strong>TataPay Official Instagram</strong>
            <span>Official announcements and updates</span>
          </span>
          <span className="support-contact-action">
            Open
            <ArrowUpRight size={16} />
          </span>
        </a>
        {settings?.support_contact &&
          settings.support_contact !== PREVIOUS_TELEGRAM_SUPPORT_URL && (
            <section className="support-contact-card">
              <span className="support-contact-icon">
                <CircleHelp size={25} />
              </span>
              <span className="support-contact-copy">
                <strong>Support information</strong>
                <span className="whitespace-pre-wrap">{settings.support_contact}</span>
              </span>
            </section>
          )}
      </section>

      {error && (
        <p className="error-text support-settings-error" role="alert">
          {error}
        </p>
      )}

      {faqs.length > 0 && (
        <section className="support-faqs">
          <h2>Frequently asked questions</h2>
          {faqs.map((faq, index) => (
            <article className="support-faq-card" key={`${index}-${faq.question}`}>
              <h3>{faq.question}</h3>
              <p>{faq.answer}</p>
            </article>
          ))}
        </section>
      )}
    </>
  );
}
