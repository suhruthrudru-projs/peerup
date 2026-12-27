# PeerUp

A peer-tutoring website where students swap an hour of teaching for an hour of learning. No money changes hands.

**Live site:** https://peerup-app.netlify.app

## About

PeerUp is a web-based peer-tutoring platform that enables students to exchange academic knowledge without financial barriers. Designed for learners from Class 9 to undergraduate level, it replaces conventional tuition fees with a time-based credit system: teaching for one hour earns one credit, which may then be spent on learning any subject from another student. Each new member receives one complimentary credit, lowering the initial barrier to participation.

## Features

- Email and password accounts, with one free credit on joining
- Tutor listings, search and ranked matching
- One-to-one and group bookings that the tutor accepts first
- Chat, where the tutor shares the class link
- Credits and reviews after each class
- Blocking, reporting and a private page for admins to review reports

## How it is built

| Part | Technology |
|---|---|
| Website | HTML, CSS and JavaScript in one file |
| Database and accounts | Supabase (PostgreSQL) |
| Hosting | Netlify |

Credits, bookings and chat limits are enforced by database functions, not by the web page.

## Files

- `index.html`: the whole website
- `database.sql`: the tables, rules and functions to run in a new Supabase project

## Running your own copy

1. Create a Supabase project and run `database.sql` in its SQL editor.
2. In `index.html`, replace the project URL and publishable key in the `createClient` call with your own.
3. Host `index.html` on any static host.
4. In Supabase, set the Site URL and Redirect URLs to your site's address, and set up custom SMTP so sign-up emails reach everyone.

The publishable key in `index.html` is meant to be public. Never commit Supabase secret keys, email passwords or user data.
