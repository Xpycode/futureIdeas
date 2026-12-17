# Sun window

**Status:** Inbox · **Updated:** 2026-12-17

An iPhone app that checks the forecast and warns when sunshine is forecast for the day after tomorrow within a time span the user chose, so there are two days to plan around it.

## Problem and current workaround

Someone who wants to use sunny hours (a walk, photography, outdoor work, drying laundry, a day off) has to remember to open a weather app, look two days ahead and read the hourly forecast for the hours that matter. Weather apps alert on rain and severe weather, not on good weather in a chosen window.

Possible workaround today, untested: a Shortcuts personal automation that runs each morning, gets the hourly forecast and shows a notification when a condition is met. If that works well enough, no app is needed.

## Possible solution

```
Settings                         Notification, Monday 08:00
┌──────────────────────────┐     ┌──────────────────────────────────┐
│ Place      Current / Pin │     │ ☀ Sun on Wednesday 14:00–17:00   │
│ Hours      14:00 – 18:00 │     │ 3 of 4 hours mostly clear        │
│ Days       Mon–Fri       │     └──────────────────────────────────┘
│ Sunny if   ≥ 2 h clear   │
│ Check at   08:00         │
└──────────────────────────┘
```

Smallest useful version:

- **One place, one time span, one rule.** Place is the current location or a pinned spot. The time span is a start and end hour, with optional weekdays.
- **"Sunshine" is defined by a threshold**, for example at least N daytime hours in the span with low cloud cover or a clear or mostly clear condition. The rule and its threshold are the main design question.
- **A daily check** looks at the day after tomorrow and sends one local notification when the rule is met. Optionally a second check the next day that confirms or cancels ("Wednesday no longer looks sunny").
- **A widget** showing the span for the next three days would cover the glance without notifications.

## Evidence and open questions

Known:

- **2026-12-17, owner check:** the built-in Shortcuts action *Get Weather Forecast* offers no hourly option on the owner's iPhone, so a shortcut can't check a time span with Apple's forecast. A shortcut could still call a weather web service (Open-Meteo, no key needed) with *Get Contents of URL*; not yet tried.

Assumptions to verify before going further:

- **Data source.** Apple WeatherKit gives an hourly forecast with condition and cloud cover on iOS; Open-Meteo is a free alternative with an hourly sunshine-duration field. Check which fields each offers, their forecast range, terms and cost.
- **Running the check on time.** iOS background refresh is not guaranteed to run at a set hour. Options: background app refresh with best effort, a server that sends push notifications, or letting the user's Shortcuts automation trigger it. This decides how much infrastructure the idea needs.
- **Forecast skill two days out.** Cloud cover is less reliable 48 hours ahead than precipitation. How often would a "sun on Wednesday" alert turn out wrong? A follow-up confirm/cancel message may matter more than the first alert.
- **Why two days ahead?** Is that a fixed need (time to book or rearrange) or should "days ahead" be a setting?
- Personal usefulness and demand from others are separate questions; several weather apps offer custom alerts, so check whether one already does "sun in my window".

## Next investigation

Can it be done without an app? The built-in forecast action has no hourly data, so build the Shortcuts automation on Open-Meteo's hourly sunshine duration instead, for one place and one span. Let it run for two weeks and note each alert against what the weather actually was. Worth building an app if the shortcut is awkward to set up or unreliable to trigger; park it if the shortcut covers the need.

## Related material

- Inbox entry, 2026-12-17, in [INBOX.md](../../INBOX.md).
