# PeerUp

A peer-tutoring website where students teach other students, for a price they set or for learning credits.

**Live site:** https://peerup-app.netlify.app

## About

PeerUp is a web-based peer-tutoring platform that connects students who need academic support with students who can teach. Designed for learners from Class 9 to undergraduate level, it allows each tutor to set an hourly price, which learners pay directly to the tutor. PeerUp neither processes these payments nor takes a commission. Tutors may also accept learning credits: teaching for one hour earns one credit, which can be spent on lessons from other participating tutors. Each new member receives one complimentary credit.

## Features

- Email and password accounts, with one free credit on joining
- Tutor listings with hourly prices, search, price filter and ranked matching
- One-to-one and group bookings that the tutor accepts first
- Pay the tutor directly, or use a credit if the tutor takes them
- Chat, where the tutor shares the class link
- Reviews after each class
- Blocking, reporting and a private page for admins to review reports

## Payments

Payment is a private arrangement between the learner and the tutor. PeerUp shows the price and records it on the booking, but it does not collect, hold, confirm or refund money.

## How it is built

| Part | Technology |
|---|---|
| Website | HTML, CSS and JavaScript in one file |
| Database and accounts | Supabase (PostgreSQL) |
| Hosting | Netlify |

Prices on bookings, credits and chat limits are enforced by database functions, not by the web page.

## Files

- `index.html`: the whole website
- `database.sql`: the tables, rules and functions to run in a new Supabase project

## Running your own copy

1. Create a Supabase project and run `database.sql` in its SQL editor.
2. In `index.html`, replace the project URL and publishable key in the `createClient` call with your own.
3. Host `index.html` on any static host.
4. In Supabase, set the Site URL and Redirect URLs to your site's address, and set up custom SMTP so sign-up emails reach everyone.

The publishable key in `index.html` is meant to be public. Never commit Supabase secret keys, email passwords or user data.
