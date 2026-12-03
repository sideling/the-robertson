# Robertson

A personal iPhone app for your Oura Ring, built on Oura's official API (OAuth2, v2).

- **Today**: readiness, sleep and activity scores, lowest heart rate, HRV, hours slept, your latest heart rate and a 24-hour heart-rate chart, plus anything unusual worth noting.
- **Trends**: readiness, sleep, resting HR, HRV, sleep hours and steps over 7 days to 1 year.
- **History & storage**: everything is saved on the phone with SwiftData (the first sync pulls a year of daily data and two weeks of heart rate), so you keep your history.
- **Alerts**: local notifications when readiness is low, resting HR is 5+ bpm above your 30-day norm, HRV is 20%+ below it, temperature is up 0.5 °C or more, or sleep score is under 60.
- **AI coach**: ask questions in plain English. Your last 30 days go to Claude (`claude-opus-5-5`) with each question.

Requirements: a Mac with Xcode 15 or newer, iOS 17 or newer, an active Oura Membership, and an Anthropic API key if you want the coach.

## 1. Oura developer app

1. Go to <https://cloud.ouraring.com/oauth/applications> and open your app (or create one).
2. Add this **Redirect URI** exactly: `robertson://oauth/callback`
   (Keep `http://localhost:8787/callback` too if you like; it's harmless.)
3. Generate a **new client secret**. The old one was shared in a chat.

## 2. Build on your Mac

```bash
brew install xcodegen          # one-time
git clone https://github.com/sideling/the-robertson.git
cd the-robertson
git checkout claude/oura-ring-connection-7s8oqs
xcodegen generate              # creates Robertson.xcodeproj
open Robertson.xcodeproj
```

In Xcode: select the **Robertson** target → **Signing & Capabilities** → choose your Team (a free Apple ID works for your own phone). If the bundle ID is taken, change `com.sideling.robertson` to something unique.

Pick an iPhone simulator or your plugged-in iPhone, then press **Run** (⌘R).

## 3. First launch

1. **Settings** tab → paste your Oura **Client ID** and **Client secret**.
2. Tap **Connect Oura**, log in, then tap **Allow**. The first sync starts automatically.
3. Optional: turn on **Recovery alerts**, and paste an **Anthropic API key** (from platform.claude.com) for the coach.

All secrets are stored in the iPhone Keychain, never in this repo.

## Notes

- **Heart rate isn't live.** The ring uploads only when it syncs with the Oura app, so "latest" means your last sync.
- **Background refresh** runs when iOS decides, typically every few hours. Opening the app always syncs if the data is over 15 minutes old.
- **Tokens:** Oura access tokens last 30 days. The app refreshes them automatically using the single-use refresh token.
- **Personal use only:** the client secret lives on your phone, which is fine for a one-person app. If you ever ship this to other people, move the token exchange to a small backend.

## Project layout

```
project.yml                     XcodeGen spec (generates the Xcode project)
Robertson/App/                  App entry, background refresh
Robertson/Models/Records.swift  SwiftData models (DaySummary, HeartRateSample)
Robertson/Services/             OuraAuth (OAuth), OuraClient (API), SyncService,
                                AlertService, CoachService (Claude API), Keychain
Robertson/Views/                Today, Trends, Coach, Settings screens
```
