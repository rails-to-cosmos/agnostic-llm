# Gemini web provider

The `gemini-web` provider sends prompts to a selected `gemini.google.com` tab through Gemini Web Companion's local bridge. Your Google sign-in stays in Chrome.

1. In the Gemini Web Companion checkout, run `npm install` and `npm link`.
2. Start `gemini-web-bridge` in a terminal and run `gemini-web-bridge token` in another terminal.
3. Load the extension from `gemini-web-companion` in `chrome://extensions` and reload a signed-in Gemini tab.
4. In the extension popup, paste the bridge token, click **Pair bridge**, then click **Use this chat for API** on the chat you want.
5. Reload `agnostic-llm` or restart Emacs. In the transient, choose `gemini-web` with `-m`, then open a session with `c` or a prompt with `p`.

The bridge binds to `127.0.0.1:8765` and requires the token for HTTP and WebSocket requests. It pins each `agnostic-llm` session to the selected tab after the first request. The selected tab must stay open. New sessions start in the selected chat; choose a different chat in the popup before the first prompt to use it instead.

The CLI also accepts `gemini-web --print "prompt"`. Interactive vterm sessions accept one line per prompt. Inline bubbles accept multiline prompts and return the completed response. Gemini's website controls the model. The provider has no local transcript for `agnostic-llm-show-last-response`.
