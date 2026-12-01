import React, { useEffect } from "react";
import { Link } from "react-router-dom";
import { ArrowLeft, ShieldCheck } from "lucide-react";

const Section = ({ id, title, children }) => (
  <section id={id} className="scroll-mt-24 border-t border-slate-200 pt-8">
    <h2 className="font-serif text-2xl font-semibold text-[#0F1B4C]">{title}</h2>
    <div className="mt-3 space-y-3 text-[15px] leading-7 text-slate-600">{children}</div>
  </section>
);

export default function PrivacyPolicy() {
  useEffect(() => {
    const previousTitle = document.title;
    document.title = "Privacy Policy | C Maths";
    return () => { document.title = previousTitle; };
  }, []);

  return (
    <div className="min-h-screen bg-[#F8FAFC] px-5 py-12 sm:px-8 sm:py-16">
      <article className="mx-auto max-w-4xl overflow-hidden rounded-3xl border border-slate-200 bg-white shadow-[0_24px_80px_-45px_rgba(15,27,76,0.35)]">
        <header className="bg-gradient-to-br from-[#0F1B4C] via-[#173485] to-[#6D28D9] px-6 py-10 text-white sm:px-12 sm:py-14">
          <Link to="/" className="inline-flex items-center gap-2 text-sm font-semibold text-white/80 transition hover:text-white">
            <ArrowLeft size={16} /> Back to C Maths
          </Link>
          <div className="mt-8 flex items-center gap-3">
            <span className="rounded-2xl bg-white/15 p-3"><ShieldCheck size={28} aria-hidden="true" /></span>
            <div>
              <p className="text-xs font-semibold uppercase tracking-[0.24em] text-blue-200">Your privacy matters</p>
              <h1 className="mt-1 font-serif text-4xl font-semibold sm:text-5xl">Privacy Policy</h1>
            </div>
          </div>
          <p className="mt-5 max-w-2xl text-sm leading-6 text-white/75">
            This policy explains how C Maths collects, uses, protects, and shares information when you use our website and Android application.
          </p>
          <p className="mt-4 text-xs font-semibold text-white/70">Effective and last updated: 19 October 2026</p>
        </header>

        <div className="space-y-9 px-6 py-10 sm:px-12 sm:py-12">
          <Section title="1. Who we are">
            <p>C Maths is a mathematics learning service offering practice questions, tests, videos, learning resources, progress analytics, leaderboards, referrals, and paid subscriptions. In this policy, “C Maths”, “we”, “us”, and “our” refer to the operator of the C Maths website and Android app.</p>
          </Section>

          <Section title="2. Information we collect">
            <p>Depending on how you use C Maths, we may collect:</p>
            <ul className="list-disc space-y-2 pl-6">
              <li><strong className="text-slate-800">Account information:</strong> name, email address, mobile number, class level, student ID, referral code, profile photograph, and authentication identifiers.</li>
              <li><strong className="text-slate-800">Authentication information:</strong> securely hashed passwords, Google sign-in information, and Firebase phone authentication identifiers. We do not store the OTP sent to your phone as a permanent account credential.</li>
              <li><strong className="text-slate-800">Learning activity:</strong> questions attempted, answers, test submissions, scores, marks, points, rank, strengths, weaknesses, progress, and activity dates.</li>
              <li><strong className="text-slate-800">Content you provide:</strong> profile images, doubt or discussion messages, replies, and files that you choose to upload.</li>
              <li><strong className="text-slate-800">Subscription and payment records:</strong> selected plan, amount, currency, Razorpay order/payment identifiers, and payment status. Card, bank, and UPI credentials are processed by Razorpay and are not stored by C Maths.</li>
              <li><strong className="text-slate-800">Technical information:</strong> app or browser version, device and network information, request logs, error details, and security events needed to operate and protect the service.</li>
            </ul>
          </Section>

          <Section title="3. How we use information">
            <p>We use information to:</p>
            <ul className="list-disc space-y-2 pl-6">
              <li>Create and secure accounts and verify mobile numbers.</li>
              <li>Provide questions, tests, videos, results, leaderboards, and personalised learning analytics.</li>
              <li>Process subscriptions, verify payments, and activate premium access.</li>
              <li>Save progress, administer referrals, respond to support requests, and send service notices.</li>
              <li>Prevent fraud, abuse, unauthorised access, and violations of our service rules.</li>
              <li>Diagnose errors and improve the reliability, safety, and educational quality of C Maths.</li>
            </ul>
            <p>We do not sell personal information and we do not use student data for third-party advertising.</p>
          </Section>

          <Section title="4. App permissions">
            <ul className="list-disc space-y-2 pl-6">
              <li><strong className="text-slate-800">Camera and files/photos:</strong> used only when you choose to upload a profile image, answer, or supporting file.</li>
              <li><strong className="text-slate-800">Notifications:</strong> used to show learning, test, account, or service reminders when permission is granted.</li>
              <li><strong className="text-slate-800">Internet and network state:</strong> required to connect to C Maths, Firebase, and payment services.</li>
            </ul>
            <p>You may control optional permissions in your device settings. Disabling them may limit the related feature.</p>
          </Section>

          <Section title="5. Service providers and sharing">
            <p>We disclose information only when needed to operate C Maths, comply with law, or protect users. Our service providers include:</p>
            <ul className="list-disc space-y-2 pl-6">
              <li><strong className="text-slate-800">Google Firebase:</strong> phone authentication and Google sign-in.</li>
              <li><strong className="text-slate-800">Razorpay:</strong> payment processing and payment verification.</li>
              <li><strong className="text-slate-800">Render and database infrastructure providers:</strong> hosting the API and application data.</li>
              <li><strong className="text-slate-800">Google Play and linked content providers:</strong> app distribution and content opened at your request.</li>
            </ul>
            <p>These providers process information under their own privacy terms and security obligations. We may also disclose information when legally required or during a legitimate business transfer with appropriate safeguards.</p>
          </Section>

          <Section title="6. Data retention and security">
            <p>We retain account, learning, and transaction records while your account is active and for as long as reasonably necessary to provide the service, meet legal and accounting requirements, resolve disputes, and prevent fraud. Data no longer required is deleted or anonymised where reasonably practicable.</p>
            <p>We use access controls, encrypted network connections, password hashing, restricted administrator permissions, and payment-signature verification. No electronic system is completely secure, so we cannot guarantee absolute security.</p>
          </Section>

          <Section id="account-deletion" title="7. Your choices and account deletion">
            <p>
              You may review or correct available profile information inside C Maths. To request access, correction, account deletion, or deletion of associated personal data, email{" "}
              <a className="font-semibold text-blue-700 underline underline-offset-4" href="mailto:admin@cmaths.com?subject=C%20Maths%20account%20deletion%20request">admin@cmaths.com</a>{" "}
              from your registered email address. If your account uses only a phone number, include that registered number and your student ID so we can verify the request.
            </p>
            <p>After verification, we will delete or anonymise the account and learning data unless retention is required for legal, fraud-prevention, payment, or security purposes. Certain transaction records may be retained for the legally required period.</p>
          </Section>

          <Section title="8. Children and student users">
            <p>C Maths is an educational service that may be used by school students. A parent, guardian, school, or other authorised adult should provide consent where required by applicable law. We collect only the information needed to provide and protect the learning service. Parents or guardians may contact us to request access to, correction of, or deletion of a child’s information, subject to identity and guardianship verification.</p>
          </Section>

          <Section title="9. International processing">
            <p>Our service providers may process information in locations outside your state or country. Where this occurs, we rely on the provider’s safeguards and applicable contractual or legal protections.</p>
          </Section>

          <Section title="10. Policy changes">
            <p>We may update this policy when our services or legal obligations change. The latest version will remain available at this URL, with the effective date shown at the top. Material changes may also be announced in the app or on the website.</p>
          </Section>

          <Section title="11. Contact us">
            <p>For privacy questions or requests, contact C Maths at{" "}<a className="font-semibold text-blue-700 underline underline-offset-4" href="mailto:admin@cmaths.com">admin@cmaths.com</a>.</p>
          </Section>
        </div>
      </article>
    </div>
  );
}
