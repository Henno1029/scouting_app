# Troop Manager AI helper

Lets phones and other computers use the AI (Ollama) on the troop's own
computer, so the work happens on that computer's GPU.

A phone leaves its request in the troop's own Firebase. This helper picks it
up, runs it on this computer's Ollama, and writes the answer back. Scout data
only goes between the troop's Firebase and this computer. It never goes to an
AI service on the internet.

## Set it up (once)

1. Make sure Ollama is installed and running on this computer, with the
   `qwen3:8b` model (`ollama pull qwen3:8b`) for questions and sorting, and
   the `qwen3.5` model (`ollama pull qwen3.5`) for reading scanned meal
   worksheets, sign-in sheets, permission slips and the Scanner Challenge.
2. Install Node.js from https://nodejs.org if it isn't installed.
3. Double-click `start_ai_helper.bat`. The first time, it installs what it
   needs, then asks for the troop join code. In the app, the join code is on
   the Troop Account page (the cloud button on the home page).
4. In the app, an Admin opens **Troop Members** and taps
   **Use AI helper (this computer's name) to answer**.

The window then says "Approved. Answering questions for the troop."

## Every day

- Keep the helper window open (it can be minimized). While it's running and
  Ollama is on, phones get answers right away.
- When this computer is off, phones offer to put the question on queue. The
  helper answers queued questions when it starts again, and the person who
  asked gets a notification in the app.
- To have it start by itself when you sign in to Windows, double-click
  `start_with_windows.bat`. `stop_starting_with_windows.bat` undoes that.

## Good to know

- The helper's sign-in is saved in `%APPDATA%\TroopManagerAI\account.json`.
  Delete that file to set it up again, for example for a different troop.
- An Admin can stop using it at any time from Troop Members, or remove the
  "AI helper" member.
- It only talks to Ollama on this computer (`127.0.0.1:11434`). Answers are
  deleted after 30 days, and the request (with the troop data) is cleared as
  soon as it's answered.
