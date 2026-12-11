# Hush — lightweight voice chat (Windows + Android)

1. **Supabase (free backend):** create a project at supabase.com → SQL Editor → paste `supabase/setup.sql` → Run.
   Then Authentication → Sign In / Providers → Email → turn OFF "Confirm email".
   Copy your Project URL and anon/publishable key (Project Settings → API).
2. **GitHub:** create a repo, upload everything in this folder (including `.github`).
   Repo → Settings → Secrets and variables → Actions → add `SUPABASE_URL` and `SUPABASE_ANON_KEY`.
   Optional for calls across strict networks: `TURN_URL`, `TURN_USER`, `TURN_PASS`.
3. **Build:** Actions tab → "Build Hush" → Run workflow. When done (~10 min), download
   `Hush-Android-apk` and `Hush-Windows` from the run page.
   Windows: unzip and run `hush.exe` (keep all files in the folder together).
