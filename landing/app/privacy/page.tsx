import Link from "next/link"
import type { Metadata } from "next"

import { support } from "@/lib/support"

export const metadata: Metadata = {
  title: "Privacy Policy - Clouded",
  description: "Privacy policy for Clouded on iPhone and Mac",
}

export default function PrivacyPage() {
  return (
    <main className="mx-auto max-w-3xl px-4 py-16">
      <Link href="/" className="text-sm text-muted-foreground hover:text-foreground mb-8 inline-block">
        &larr; Back to home
      </Link>

      <h1 className="text-3xl font-bold mb-8">Privacy Policy</h1>
      <p className="text-sm text-muted-foreground mb-8">Last updated: December 16, 2026</p>

      <div className="prose prose-neutral dark:prose-invert max-w-none space-y-6">
        <section>
          <h2 className="text-xl font-semibold mb-3">Overview</h2>
          <p className="text-muted-foreground">
            Clouded is a productivity app for iPhone and Mac. It has no accounts, no ads
            and no tracking. Your items are stored on your devices and, if you use
            iCloud, in your own private iCloud account, which we can&apos;t read. We only
            hold a copy of your items if you choose to connect an AI agent, described
            below.
          </p>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Data Storage and iCloud Sync</h2>
          <p className="text-muted-foreground">
            Your tasks, goals, notes, projects, brain dumps, categories and monthly
            totals are stored on your device. If you are signed in to iCloud, versions
            of Clouded that sync also keep them in your private iCloud database, so they
            stay the same on your iPhone and Mac. Apple stores that data under its own
            privacy policy.
          </p>
          <p className="text-muted-foreground mt-3">
            Deleting the app doesn&apos;t delete what is already in iCloud. You can remove it
            in your device&apos;s iCloud storage settings.
          </p>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Permissions</h2>
          <p className="text-muted-foreground mb-2">Clouded asks before using any of these:</p>
          <ul className="list-disc pl-6 space-y-2 text-muted-foreground">
            <li>
              <strong>Calendar</strong> &mdash; Used to show your upcoming events and to add the
              events you create. Clouded only sends calendar events to our server if you connect
              an AI agent.
            </li>
            <li>
              <strong>Microphone</strong> &mdash; Used only while you dictate a task or brain
              dump. Clouded does not keep the recording or send it to our server.
            </li>
            <li>
              <strong>Speech Recognition</strong> &mdash; Turns what you say into text using
              Apple&apos;s speech recognition. This can happen on your device, or Apple may
              process the audio on its servers.
            </li>
            <li>
              <strong>Notifications</strong> &mdash; Used to remind you about tasks and focus sessions.
            </li>
          </ul>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Website</h2>
          <p className="text-muted-foreground">
            This website doesn&apos;t use analytics, advertising or tracking cookies.
          </p>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Connecting an AI Agent (Optional)</h2>
          <p className="text-muted-foreground">
            The iPhone app lets you connect an AI agent of your choice. This is off unless you turn
            it on. While it is on, a copy of your tasks, goals, projects, notes, brain dumps,
            categories, monthly totals and upcoming calendar events is stored on our server so your
            agent can read and change them. The copy is encrypted with a key that only your iPhone
            and the agents you connect can unlock. Anything your agent reads is sent to the company that
            runs that agent and is covered by its privacy policy. Turning off agent access in the app
            disconnects every agent and erases the copy from our server. Turn it off before you delete
            the app, because deleting the app doesn&apos;t erase the copy.
          </p>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Service Providers</h2>
          <p className="text-muted-foreground">
            Clouded contains no advertising or analytics software. Apple provides iCloud
            and speech recognition. If you connect an AI agent, the encrypted copy is
            kept with the companies that host our server and its database. We do not
            sell your data or share it for advertising.
          </p>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Changes to This Policy</h2>
          <p className="text-muted-foreground">
            We may update this privacy policy from time to time. Changes will be posted on this
            page with an updated revision date.
          </p>
        </section>

        <section>
          <h2 className="text-xl font-semibold mb-3">Contact</h2>
          <p className="text-muted-foreground">
            If you have questions about this privacy policy, contact us through{" "}
            <a href={support.href} className="text-primary hover:underline">
              {support.label}
            </a>.
          </p>
        </section>
      </div>
    </main>
  )
}
