# Model routing: one list, drop what fails

Owner request 2026-12-22. **Status: spec only, not built.**

Applies to every function that calls an AI model over the network and could use more than one model. Part A is general
and can be copied to another project. Part B is NovaDrive's list and what changes in its code.

## Why

On 2026-12-22 the owner asked for Christmas events in Macau and was told there were none. One cause: the step that checks
an event's place and time could use only one model. That model's free quota had run out, the error was hidden, and every
event was thrown away. Two other models with quota left were already used elsewhere in the app.

---

# Part A. Rules

## 1. One list

1. The app has **one ordered list of models**. No function has its own list or a model name written in its code.
2. Each model on the list says what it can do: `text`, `search`, `check`, `picture`, and so on.
3. A function asks for an ability, not a model. It gets the models that have it, in list order.
4. Every function needs at least two models. A function with one must be named in Part B, with the reason and what the
   user sees when it fails.

## 2. Each call

1. Take the first model still on the list that has the ability.
2. If it fails, act by the table in section 3 and send the same request to the next model.
3. Each model is tried at most once per call. All tries together stay inside the function's time limit.
4. The first good answer ends the call. The user notices nothing.

## 3. What counts as a failure

"Failed" does not always mean "remove". A model that is busy for a minute must not be lost.

| What happened | Try next model | Remove from list |
|---|---|---|
| Free quota or paid balance used up | Yes | **Yes** |
| Model no longer exists, or this key may not use it | Yes | **Yes** |
| Too many requests (429) | Yes | No, skip for 60 seconds |
| Server error (5xx), or no connection to that server | Yes | No, skip for 60 seconds |
| Too slow | Yes, if time is left | No, skip for 60 seconds |
| Answer is empty or unreadable | Yes | No |
| Key is wrong or missing | **No**, the same key fails everywhere | No, tell the user |
| The phone has no internet | **No** | No, tell the user |
| Our request is wrong (400) | **No**, it is our bug | No, log it |

Two rules about the table:

- Decide from the error code first, then from the vendor's published message. An unknown error is treated as a server error.
- When models are skipped for 60 seconds and no other is left, try the skipped ones instead of giving up.

## 4. Removed models

1. A removal counts for **every function at once**, including calls already running next to it.
2. It is **saved on the device**, so it survives an app restart.
3. A removed model comes back only when:
   - the user saves a new key for that vendor;
   - the user taps "Try all models again" in Settings; or
   - every model with the needed ability is gone. Then each is tried once more, at most once an hour. This finds
     a quota that was topped up.
4. The app removes a model from the saved list only. It never changes the vendor account and never turns on payment.

## 5. Never hide a failure

1. "The check failed" and "the answer is no" are different results. A function must never report the first as the second.
2. When no model is left, she says what cannot be done and why, for example: "I can't search events now. The free
   models are used up." She never says there are no events.
3. Every switch and removal writes one log line with the function, both model names and the reason. No keys and no user text.
4. **Settings shows the list**: each model as working, skipped or removed, with the reason and date.
5. When only one model is left for an ability, Settings shows a warning, before the function stops working.

## 6. Order, and adding a model

1. Free quota that expires first goes first, so less of it is wasted. A model that made mistakes in testing goes last.
2. A new model is added by one line in the list: name, abilities, expiry date.
3. A model gets an ability only after it passes that function's test on real examples.
4. An answer is checked by the same code whichever model gave it.
5. A paid model is marked `paid`. It is used only after the owner allows it, and only after all free ones.

## 7. Tests every project needs

| # | Given | Then |
|---|---|---|
| 1 | First model's quota is used up | Second model answers; the user sees a normal result |
| 2 | Next call, from a different function | The removed model is not called |
| 3 | App restarts | The removed model is still not called |
| 4 | First model gives 429, 5xx or is too slow | Second answers; the first is used again after 60 seconds |
| 5 | First model gives an unreadable answer | Second answers; the first stays on the list |
| 6 | Wrong key, no internet, or a 400 | One request only; nothing is removed |
| 7 | All models used up | The user hears that it failed and why, never "none found" |
| 8 | All used up, then one is topped up | It works again within an hour, without a restart |
| 9 | New key saved, or "Try all models again" tapped | All models are back on the list |
| 10 | Several calls at once when a quota ends | All get an answer; the model is removed and logged once |
| 11 | One model left for an ability | Settings shows the warning |

---

# Part B. NovaDrive

## 8. The list

Tested with the owner's key on 2026-12-22. All are free models on the Beijing account.

| Order | Model | Abilities | On 2026-12-22 |
|---|---|---|---|
| 1 | `qwen3.5-omni-flash` | check, picture | Used up |
| 2 | `qwen3.8-max-0902` | text | Used up |
| 3 | `deepseek-v4.1-flash` | text, search | Used up |
| 4 | `deepseek-v4.1-flash-1017` | text, search, check | Works, until 2027-01-17 |
| 5 | `kimi-k3.1-pro` | text, check | Works, until 2027-02-02 |
| 6 | `qwen4-max` | text, search | Used up |

`kimi-k3.1-pro` comes after `deepseek-v4.1-flash-1017` for `check` because in testing it gave one event another event's
place and time.

## 9. Which function uses what

| Function | Ability |
|---|---|
| Trip planner | text |
| Choosing the right place on the map | text |
| Reading events out of search results | text |
| Checking an event's place and time | check |
| Web search and place facts, when they run on these models | search |
| Reading event posters | picture |

**One exception to rule 1.4:** posters have one model. Reading them can take up to 14 calls per event, which would use up
the quota that trip planning needs. Without it the event is still shown, with no picture.

**Not covered:** her voice (Gemini or Qwen). The owner picks it in Settings, and it cannot change in the middle of a
conversation. Tavily web search is one service, not a model; its own backup is in `features/live-info.md` §47.

## 10. What changes from today

| Today | After this spec |
|---|---|
| Each function has its own list | One list with abilities |
| A used-up model is skipped until the app restarts or 24 hours pass; a second record skips it until the next day | Removed and saved until section 4 brings it back |
| Only 429 and used-up quota move to the next model | Also server errors, slow answers, missing models and unreadable answers |
| Settings names the used-up models | Settings shows every model's state, warns at one left, and has "Try all models again" |

When built, this replaces `features/live-info.md` §36 items 1 to 4, the lists in §40 item 2, and the model order in §48
item 1. The rule that only the listed models may be called (§40 item 3) stays.

**Acceptance:** the tests in section 7, run with fake replies for each function in section 9. On the phone: with a used-up
model first in the list, trip planning and event search both work, before and after a restart.

## 11. What this does not solve

Routing only uses what is left. On 2026-12-22 two of the six models still worked. When both are used up, events and trip
planning stop until a free or paid model is added.
