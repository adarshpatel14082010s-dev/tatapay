import { useState } from "react";
import { CircleHelp } from "lucide-react";
import { Dialog, DialogContent, DialogTitle, DialogDescription } from "@/components/ui/dialog";

export function AuthHelp() {
  const [open, setOpen] = useState(false);

  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="mx-auto mt-6 flex items-center gap-1.5 text-sm text-primary underline"
      >
        <CircleHelp size={16} /> Login / Sign up problem? Get help
      </button>
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="max-h-[85dvh] overflow-y-auto">
          <DialogTitle>Help with sign in</DialogTitle>
          <DialogDescription>Try these steps. Never share your password or PIN.</DialogDescription>
          <ul className="list-disc space-y-2 pl-5 text-sm text-muted-foreground">
            <li>Use the 10-digit mobile number registered with your account.</li>
            <li>If you already have an account, choose Sign in instead of Sign up.</li>
            <li>
              Check that your password is entered correctly. Password reset is not currently
              available.
            </li>
          </ul>
          <a
            href="https://t.me/TataPay_suppport_bot"
            target="_blank"
            rel="noopener noreferrer"
            className="text-sm text-primary underline"
          >
            Contact TataPay support on Telegram
          </a>
        </DialogContent>
      </Dialog>
    </>
  );
}
