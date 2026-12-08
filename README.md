# Veilnest — bootstrap

The public desktop repository is initialized with automatic releases. The full engineering-preview desktop source is not yet imported.

1. Upload the exact `veilnest-desktop-source.zip` archive into the root of `main` using GitHub's Upload files page. Do not extract or rename it.
2. The **Import verified Veilnest source** workflow verifies its SHA-256, extracts and commits the source and replaces this bootstrap README with full setup documentation.
3. Set repository variable `VEILNEST_API_URL` to the actual Railway HTTPS origin and secret `BACKEND_REPO_TOKEN` to a fine-grained read-only token scoped solely to `tasosthd/veilnest-backend`. If these are configured before importing, the import workflow starts the release workflow; otherwise start it once in Actions after configuration.
4. Subsequent code pushes to main automatically run the tests, calculate the next patch version, build Windows and macOS installers, and publish GitHub Releases. No local builds or manual tags required.

Engineering preview only. Signing, real native tunnel behavior and leak protection have not been verified. Do not put backend source, credentials, or the backend ZIP in this public repository.
