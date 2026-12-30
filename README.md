# Pooks' Books 📚

A cozy, personal book-reviewing and reading-journal desktop app. Track what you're reading, log your thoughts, and watch your reading goals fill in — all in a warm, card-based "Cozy Journal" interface.

![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Windows%20%7C%20Linux-lightgrey)
![Flutter](https://img.shields.io/badge/built%20with-Flutter-02569B?logo=flutter)

## What It Does

Pooks' Books is a personal reading journal — think of it as a diary for your books, not just a list of titles. Log books you're reading, want to read, or have finished, then write full reviews with your own custom fields for feelings, characters, and favorite quotes.

### Features

- **Status-based library** — Books stand on shelves by status: *Reading*, *Want to Read*, and *Read*. Point at one and it turns to show its cover
- **Books that open** — Opening a book swings its cover open to your review, with the details on the left page and your thoughts on the right
- **Rich reviews** — Rate books, jot your favorite quote, and track whether you'd recommend it with simple Yes / Maybe / Not Really pills
- **Feelings & characters tracking** — Tag how a book made you feel with multi-select chips (add your own), and keep a running, growable list of characters
- **Cover art** — Choose from covers found through the Open Library API, use your own picture, or keep the drawn cover
- **Your colors** — Pick from eight color sets for the app and its logo, in light or dark, and choose a color for each book's cover and spine
- **Sort, filter and shortcuts** — Find books by author, series, feeling or rating, and use the keyboard shortcuts shown beside each button
- **Reading goals dashboard** — Set a goal for the year and watch it fill in, and see how much of your library you've read
- **Auto-updates** — The app checks for and installs new versions on its own, so you're always on the latest release
- **Backups** — Save your library to a file whenever you like, or have it backed up daily, weekly or monthly to a folder or drive you choose
- **Works offline** — Your library is stored on your own computer, and no account is needed
- **Optional sync** — Create a free account to keep the same library on all your computers. Changes sync automatically, and the newest edit of a book wins

## Built With

- **[Flutter](https://flutter.dev) / Dart** — cross-platform desktop UI framework
- **sqflite_common_ffi** — local SQLite database
- **[Supabase](https://supabase.com)** — optional accounts and sync
- **fl_chart** — reading progress donut chart
- **http** — networking for cover art lookups
- **[Open Library API](https://openlibrary.org/developers/api)** — book cover art
- **auto_updater** — in-app update checking and installation

## Privacy

- **Without an account**, your library stays on your computer. The only book details sent anywhere are the title and author when you use *Find Cover*, which searches Open Library.
- **With an account**, your email address and a copy of your library, including your reading goals and any cover pictures you add, are stored online with Supabase. Other users can't see your books or pictures, but the person who runs Pooks' Books technically could.
- You can sign out or delete your account at any time from the **Account** screen. Deleting it removes your online copy, including your pictures, and keeps the books on your computer.

## Compatibility

| Platform | Status |
|---|---|
| macOS 13 (Ventura) or later | ✅ Supported (auto-updates included) |
| Windows | 🚧 Coming soon |
| Linux | 🚧 Coming soon |
| Mobile (iOS/Android) | 🚧 Planned for a future release |

## Download & Installation

1. Go to the [**Releases**](../../releases) page of this repository.
2. Download the zip file for your operating system from the latest release.
3. Unzip the file and move the app to your **Applications** folder (macOS) or wherever you keep your programs (Windows/Linux).
4. Open the app.

### "Unidentified Developer" Warning (macOS)

Since this app isn't distributed through the App Store or signed with a paid developer certificate yet, macOS may block the first launch with a warning. Here's how to get past it:

1. Try to open the app — you'll see a warning that it's from an unidentified developer and can't be opened.
2. Open **System Settings → Privacy & Security**.
3. Scroll down to the **Security** section — you'll see a message that "Pooks' Books" was blocked.
4. Click **Open Anyway**.
5. Confirm by clicking **Open** in the follow-up prompt (you may need to enter your password or use Touch ID).

*(Alternative: right-click (or Control-click) the app icon → **Open** → **Open** again in the dialog that appears.)*

> **Note:** This warning appears because the app isn't yet code-signed with a paid developer certificate — not because anything is actually wrong with it. Code signing is on the roadmap for a future release.