# Pakdaan

**Play it:** https://obaid2705.github.io/PakDaan/

**The Pakistan Quiz Adventure.** A pixel-art trivia game about Pakistan that runs in any browser, on phones and laptops.

## What's in the game

- **Story mode:** 100 levels on a map, from Karachi to Gilgit, told as one connected journey. Each level has a short story, and the answers to its quiz are hidden inside it.
- **Daily 5:** five questions every day, the same for every player, taken in a fixed order so no question comes back for about five months. Each player's streak and best streak are kept on the server and shown on the Daily 5 card. The result can be shared as a row of green and red squares.
- **Passport:** a stamp for the first story level, then one for each of the 16 places on the map when its last level is cleared. A stamp turns gold when every level of that place has three stars. Stamp counts show on the Story board.
- **Single player:** quick games with Easy, Medium and Hard difficulty, picked from topics or cities.
- **Multiplayer:** 2 to 4 players taking turns on one screen.
- **Report a question:** after each answer, and in a level's question review, a Report button lets a player flag a question: the answer is wrong, another option is also right, the question is unclear, a typo, or something else, with an optional short note. Reports wait on the device until it's online.
- **Pakistan Exam:** 50 questions, unlocked after all 100 levels. Passing it earns a certificate that can be saved as a PDF or an image, or shared.

The question bank has 1,000 questions, each rated 1 to 3 stars. In single player, a question you've seen doesn't come back until you've seen every question in that topic. The 100 story levels keep a fixed set of 500 questions, so adding questions never changes a level.


| Stars | Meaning |
|---|---|
| ★ | Well known: most Pakistanis know it |
| ★★ | Known to fans and travellers |
| ★★★ | Facts few people know |

## How it's built

- The whole game is one file, `index.html`. It needs no build step. It loads Google Fonts and, for the online features, the Supabase client.
- Progress and players are saved in the browser's local storage, on the player's own device.
- The globe and map use WebGL, with a 2D canvas fallback.
- `manifest.webmanifest` and the icons let players add the game to their home screen. `share.png` is the picture shown when the link is shared.
- `sw.js` keeps the game on the device after the first visit, so it plays with no connection. The page is fetched fresh when online, so updates still arrive; the Story board and backup need a connection.
- `privacy.html` is the privacy policy. In the game, How to play > Privacy and your data links to it and has a Delete my data button, which removes the device's anonymous account on the server (with everything linked to it, through `delete_my_data()`) and then clears the device.

## Run it locally

Open `index.html` in a browser, or serve the folder:

```bash
python3 -m http.server 8000
```

Then visit http://localhost:8000.

## Credits

Designed and directed by Obaid. Built with AI assistance (Claude).

## Online features (Supabase)

The game talks to a Supabase project for the Story board (levels and stars from Story mode) and a cloud backup of each device's save.
Everything is optional: without a connection the game plays normally. Scores from quick games stay on the player's own device.

- Players are signed in anonymously per device, once the device has a player. No email or password is asked for.
- Only the public publishable key is in `index.html`. Access is enforced by row-level security in the database:
  each device can read and write only its own save, and the Story board can only be written through database functions:
  `record_level` takes each finished story level, works out pass, fail and stars on the server, moves a player on one level at a time (at most 20 levels in 10 minutes) and keeps a pass/fail log for every level;
  `sync_story_progress` follows the players on a device (at most 9), so deleted players leave the board and renamed players keep their place. Offensive names never reach the board.
- `private.level_funnel` shows, level by level, how many players tried, passed and failed.
- `report_question` takes question reports (one per question per device, at most 5 a minute and 30 a day per device; email addresses, links and phone numbers are removed from notes). `private.question_flags` lists them, one line per question with the question's words, the most reported first. The words come from `private.questions`, a copy of the bank; after adding or changing questions, run `node tools/question-bank-sql.js index.html > bank.sql` and run bank.sql in Supabase's SQL editor (it adds new questions and updates changed ones).
- The schema lives in `supabase/migrations/`.
