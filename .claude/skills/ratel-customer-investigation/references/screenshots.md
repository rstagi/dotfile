# Screenshots with BrowserOS neo

Read this file in phase 4. Load the `browseros-neo` skill first. Its tools load on demand: load them in one `ToolSearch` call (`select:mcp__browseros-neo__name_session,mcp__browseros-neo__tabs,mcp__browseros-neo__navigate,mcp__browseros-neo__wait,mcp__browseros-neo__screenshot,mcp__browseros-neo__run,mcp__browseros-neo__snapshot`).

BrowserOS neo has a live sign-in to app.ratel.sh. Do not use `agent-browser` or a headless browser: they are not signed in and stop at `accounts.ratel.sh/sign-in`.

## Procedure

1. Name the session: `name_session` with name `<customer> evidence`, category `internal-tools`, and a summary with no customer name.
2. Run `tabs action="list"`. Keep the `session` value of the reply and pass it on each later call.
3. Open your own tab: `tabs action="new"` with the first link. Keep the page id.
4. For each link of the message, in the order of the message:
   1. `navigate` the page to the link.
   2. Wait for data, not for time. Use `wait for="text"` with a value that only shows when the data is there, `timeout` 30000:
      - Explore: a column name of the RQL (for example the alias `share_cut`), or a value of the result. "RQL query" shows before the result, so it is not enough.
      - Traces: a tool name or a trace value. One trace: "How this turn ran".
      - Agent health: a task name.
   3. If `matched` is false, take a small screenshot and look at it. The page can show a refusal ("A metric cannot be drawn as …", "The link is damaged.", "forbidden", no access). Fix the link. Do not capture a page with an error.
   4. Take `screenshot` with `fullPage: true` and `format: "png"`.
   5. Save it (see below).
   6. Look at the saved PNG with Read. Check that it shows what the message point says.
5. Leave the tab open at the end, so that the user can look at it.

To open a span in a trace before the capture, use one `run` call: `page.snapshot({mode: "interactive"})`, find the ref of the tree item, `page.click(ref)`, then `page.waitForText(...)`. Then take the screenshot.

## Save the image

The screenshot tool returns the image inline. Claude Code also writes a large image to a file in the tool-results folder of the session:

```sh
ls -t ~/.claude/projects/*/*/tool-results/mcp-browseros-neo-blob-*.png | head -1
```

Take the newest file right after the screenshot. Crop it and save it as `.beluga/scratch/<customer>-post/NN-name.png` (`NN` = the number of the message point, for example `01-cutoff.png`, `01b-cutoff-trend.png`):

```sh
python3 ~/.claude/skills/ratel-customer-investigation/scripts/crop.py "$BLOB" .beluga/scratch/<customer>-post/01-cutoff.png
python3 ~/.claude/skills/ratel-customer-investigation/scripts/crop.py "$BLOB" OUT.png LEFT TOP RIGHT BOTTOM   # a box in CSS px
```

The script removes the left rail by default. It assumes a window 1,456 CSS px wide. If the window has another width, read it (`run`: `return await page.evaluateInPage(() => innerWidth)`) and set `CSS_WIDTH`.

If no blob file exists, ask the user how to save screenshots. Do not paste base64 into a file by hand.

## Privacy checks for each image

- The image shows only the customer's project. The left rail has the organization switcher: crop it away.
- No API key, no token, no secret, no settings page with keys.
- No email address or name of an end user of the customer, unless the customer already knows it is in the trace. When a trace shows the content of a user message, prefer a panel with numbers.
- No data of a different customer and no Ratel admin page.

If an image fails a check, crop it again or choose a different page.
