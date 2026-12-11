# Plumb: deploy guide

Plumb as a public website, with sign-in, books saved to each person's account, share links for accountants and the AI tax assistant.

## What's in this folder

| Path | What it is |
|---|---|
| `public/index.html` | The app. It still works without an account: books are saved in the browser until someone signs in. |
| `api/ai.js` | The server function for the tax assistant. It holds your Anthropic key, checks the person is signed in, enforces a daily limit and calls Claude. |
| `api/config.js` | Gives the page your public Supabase settings. |
| `api/delete-account.js` | Lets someone permanently delete their account and data. |
| `supabase/schema.sql` | Creates the database tables and the security rules. |
| `vercel.json` | Security headers for the site. |
| `.env.example` | The settings you'll enter in Vercel. |

## What you need (all have free tiers to start)

1. **Supabase** account: supabase.com (database and sign-in)
2. **Anthropic** account: console.anthropic.com (the AI)
3. **Vercel** account: vercel.com (hosting)
4. **GitHub** account: github.com (the easiest way to get the folder onto Vercel)

Budget about an hour the first time.

---

## Step 1: Set up Supabase

1. Create a new project. Pick a strong database password and save it somewhere safe.
2. Open **SQL Editor → New query**, paste in all of `supabase/schema.sql`, then click **Run**. You should see "Success."
3. Open **Project Settings → API** and copy three values:
   - **Project URL**: this becomes `SUPABASE_URL`
   - **anon public** key: this becomes `SUPABASE_ANON_KEY`
   - **service_role** key: this becomes `SUPABASE_SERVICE_ROLE_KEY`. **This one is a secret.** It bypasses all security rules, so only put it in Vercel.
4. Leave this tab open. You'll come back for step 4.

## Step 2: Set up Anthropic

1. Go to console.anthropic.com → **API Keys** → **Create key**. Copy it; this becomes `ANTHROPIC_API_KEY`.
2. Under **Billing**, add credits.
3. Under **Limits**, set a **monthly spend limit** you're comfortable with. This is your safety net if usage spikes.
4. Check the model names on Anthropic's models page. If they differ from the defaults in `.env.example`, set `ANTHROPIC_MODEL` (main assistant) and `ANTHROPIC_MODEL_QUICK` (categorizing) in step 3.

## Step 3: Put the site on Vercel

1. On GitHub, create a **private** repository (for example `plumb`). Choose **uploading an existing file** and drag in everything from this folder, keeping the `api`, `public` and `supabase` folders. Commit.
2. On Vercel, click **Add New → Project**, then import that repository.
3. Leave **Framework Preset** as **Other**, and leave the build settings empty.
4. Open **Environment Variables** and add the four required values from steps 1 and 2: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `ANTHROPIC_API_KEY`. Optional: `AI_DAILY_LIMIT` (default 150 AI calls per person per day; one question usually uses 2 to 4).
5. Click **Deploy**. You'll get an address like `plumb-yourname.vercel.app`.
6. To use your own domain, open **Settings → Domains** and add it, then follow Vercel's DNS instructions.

## Step 4: Tell Supabase where your site lives

Back in Supabase, go to **Authentication → URL Configuration**:

- **Site URL**: your site's address, for example `https://plumb-yourname.vercel.app`, or your own domain once it's connected.
- **Redirect URLs**: add `https://YOUR-SITE/**`. The `/**` is needed so share links survive sign-in. Add one line for each address you use.

Then go to **Authentication → Emails** (it may be under **Settings** in your dashboard):

- Supabase's built-in email sender is for testing only and allows just a few emails per hour. **Before launch, connect your own email sender** (custom SMTP). Resend, Postmark and Amazon SES all work.
- Edit the **Magic Link** template so the email says it's from Plumb.

## Step 5: Test it

Open your site in a private browser window and check each of these:

- [ ] The sample books load, and the sidebar says "Sign in to save"
- [ ] Sign in with your email. The link arrives, and clicking it brings you back signed in.
- [ ] Change something, and the sidebar says "Saved to your account"
- [ ] Open the site on your phone and sign in with the same email. Your books are there.
- [ ] Ask the tax assistant a question. It answers with your real numbers.
- [ ] **Account and sharing → Create share link.** Open the link in another browser, sign in with a different email, and confirm you see a read-only copy and can leave a note.
- [ ] Back in your own account, the note appears under the tax assistant.
- [ ] **Delete my account** works, using a test account.

If the assistant says it isn't set up, recheck the four environment variables in Vercel and redeploy. Vercel's **Logs** tab shows errors from `api/ai.js`.

---

## How it works

- **Where data lives.** Each person's books are one row in the `books` table, and row-level security means only they can read it. The browser keeps a copy so the app works offline, then syncs about two seconds after each change.
- **Sharing.** "Create share link" stores a copy without the assistant chat, plus a random secret token. Reviewers must sign in and have the link. Stopping sharing deletes the copy, and the link stops working.
- **The AI.** The browser sends the question to `/api/ai`, and that function calls Claude. When Claude wants numbers, such as the overview or the P&L, the lookup runs in the browser and only that result is sent back. Your Anthropic key never reaches the browser.
- **Cost control.** There's a per-person daily limit (`AI_DAILY_LIMIT`) in your database, plus your monthly cap in the Anthropic console.

## Known limits of this version

- If someone edits on two devices at the same moment, the most recent save wins.
- All of a person's books are stored as one record. That's fine up to tens of thousands of transactions.
- There are no automatic bank feeds; people import CSV, OFX or QFX files. Plaid could add bank feeds later.
- There's no billing yet. Everyone who signs up gets the assistant up to the daily limit.

## Before you charge money or open sign-ups widely

- [ ] **Terms of service and privacy policy.** Link them from the sign-in screen. The privacy policy should say that questions and the figures the assistant looks up are sent to Anthropic, and how people can delete their account.
- [ ] **Billing.** Stripe Checkout plus a `plan` column you can check in `api/ai.js` is the usual next step.
- [ ] **Backups.** Supabase's Pro plan includes daily backups. The free plan doesn't.
- [ ] **Tax figures.** The 2026 brackets, standard deduction, Social Security wage base and 1099 threshold are in `public/index.html`. Search for `const T=` and `T1099`. Update them each year.
- [ ] **Professional review.** Have a CPA spot-check the tax and payroll math, and a lawyer review the disclaimers. The app is a planning tool, not tax advice, and the assistant is labeled as not a licensed CPA.
