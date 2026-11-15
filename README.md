# Specialists — services marketplace (Egypt)

- `index.html` — the mobile app (buyers, specialists, Home Pros; English + Arabic). Served by GitHub Pages and loaded by the Android app.
- `admin.html` — the admin console.
- `backend/` — PostgreSQL schema and business rules (escrow, commission, disputes, contact-info filter). `test_api.py` is the rules test suite.
- `android/` — the native Android shell (WebView) and its build scripts.

No passwords or signing keys are stored in this repository.
