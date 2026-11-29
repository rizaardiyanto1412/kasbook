# Kasbook on the App Store

The listing text, URLs and review notes for the iPhone app. The demo account's password is not here; it is in
`~/.apple-signing/apps/com.rizaardiyanto.kasbook/review-account.json` on the release Mac.

| Field | Value |
|---|---|
| Name | Kasbook |
| Subtitle (≤ 30) | Say what you spent. Done. |
| Bundle ID | com.rizaardiyanto.kasbook |
| SKU | kasbook-ios |
| Apple ID | 6840586968 |
| Primary language | English (U.S.) |
| Category | Finance (secondary: Productivity) |
| Price | Free, all countries except China mainland (needs a government license and AIGC/security filings) |
| Age rating | 4+ |
| Copyright | 2026 Riza Maulana Ardiyanto |
| Support URL | https://kasbook.rizaardiyanto.com/support |
| Marketing URL | https://kasbook.rizaardiyanto.com |
| Privacy Policy URL | https://kasbook.rizaardiyanto.com/privacy |
| Release | Automatically after approval |

## Promotional text (≤ 170)

Log a purchase in a few taps, or just tell your AI assistant what you spent. Kasbook keeps the book: daily list, calendar, budgets and clear charts.

## Description

Kasbook is a money book that keeps up with you.

Type an expense in a few taps, or connect your AI assistant and simply say what you spent: "ramen with Alex, 14.80, cash". It lands in your book with the right category and account, ready to review.

LOG IT FAST
• A calculator keypad, category grid and account picker, built for one hand
• Suggestions from your past notes, so repeat purchases take seconds
• Attach a photo of the receipt
• Income, expenses and transfers between accounts

SEE WHERE IT GOES
• Daily, calendar, weekly, monthly and summary views
• A clear pie chart of spending by category
• Monthly budgets for each category, with what is left
• Balances for cash, bank accounts and cards

LET YOUR AI DO THE TYPING
• Connect an AI assistant that supports MCP, such as Claude
• Ask it to log expenses, read a receipt, or answer "how much did I spend on food this month?"
• Entries added by your assistant are marked, so you always know where they came from

YOURS AND PRIVATE
• Your book is private to your account and kept apart from everyone else's
• No ads and no tracking
• Export all your data at any time, or delete your account in Settings
• Open source: you can also run Kasbook on your own server

## Keywords (≤ 100)

expense,budget,spending,tracker,money,finance,wallet,receipt,ledger,cash,bookkeeping,AI,assistant

## Screenshots (6.9-inch, 1320 × 2868; API display type APP_IPHONE_67)

Taken in the iPhone 17 Pro Max simulator by `OnboardingFlowTests.testStoreScreenshots` with the review account:
welcome, daily list, stats, budgets, calendar, entry form.

## Review notes

Kasbook needs an account. Please use this demo account, which already has two months of sample data:

1. Open the app and tap "I already have an account".
2. Email: appreview@rizaardiyanto.com, password: (see review-account.json).

Notes:
- New users can create an account on the first screen ("Create an account"). A short setup follows: currency, starting balances and tips.
- Account deletion: Settings → Delete account. It deletes the account and all its data.
- AI assistant (optional): Settings → AI Assistant shows the address and token to connect an MCP-capable assistant such as Claude. The app works fully without it. Entries made by an assistant show a ✦ mark; the demo account has some.
- "Use your own server" on the sign-in screen is for people who host the open-source server themselves; reviewers can ignore it.

## Publishing

`~/.apple-signing/apps/com.rizaardiyanto.kasbook/asc-publish.mjs` sets all of the above through the App Store Connect
API, in phases: `metadata`, `age`, `review`, `build`, `screenshots`, `pricing`, `availability`, `submit`. For a new
version, create the version in App Store Connect, change `VERSION` and `BUILD` in the script, then run the phases again.
Only the App Privacy answers and EU trader status are web-only.
