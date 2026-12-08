# Pakdaan

**The Pakistan Quiz Adventure.** A pixel-art trivia game about Pakistan that runs in any browser, on phones and laptops.

## What's in the game

- **Story mode:** 100 levels on a map, from Karachi to Gilgit, told as one connected journey. Each level has a short story, and the answers to its quiz are hidden inside it.
- **Single player:** quick games with Easy, Medium and Hard difficulty, picked from topics or cities.
- **Multiplayer:** 2 to 4 players taking turns on one screen.
- **Pakistan Exam:** 50 questions, unlocked after all 100 levels. Passing it earns a certificate.

The question bank has 590 questions, each rated 1 to 3 stars:

| Stars | Meaning |
|---|---|
| ★ | Well known: most Pakistanis know it |
| ★★ | Known to fans and travellers |
| ★★★ | Facts few people know |

## How it's built

- The whole game is one file, `index.html`. It needs no build step and has no dependencies except Google Fonts.
- Progress and players are saved in the browser's local storage, on the player's own device.
- The globe and map use WebGL, with a 2D canvas fallback.

## Run it locally

Open `index.html` in a browser, or serve the folder:

```bash
python3 -m http.server 8000
```

Then visit http://localhost:8000.

## Credits

Designed and directed by Obaid. Built with AI assistance (Claude).

## Online features (Supabase)

The game talks to a Supabase project for the online leaderboard, the story leaderboard and a cloud backup of each device's save.
Everything is optional: without a connection the game plays normally and queues scores to send later.

- Players are signed in anonymously per device. No email or password is asked for.
- Only the public publishable key is in `index.html`. Access is enforced by row-level security in the database:
  each device can read and write only its own save, and scores can only be added through the `submit_score` function, which checks they are possible and rate-limits them.
- The schema lives in `supabase/migrations/`.
