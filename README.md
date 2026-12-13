# SprintShift

RPE-based HIIT and SIT intervals using virtual shifting, made for hard intervals.

SprintShift is a single web page that connects to your smart trainer, a Zwift Click and a heart rate monitor over Bluetooth, straight from the browser. Nothing to install, no account.

**Open it:** https://kaplumbaja.github.io/SprintShift/

## What it does

- **Uncapped virtual shifting:** no gear limit, so 900 W+ sprints don't spin out. Zwift Click: single click ±1 gear, double click jumps several gears, both buttons together toggle sprint and recovery gears.
- **Coach workouts as plain text:** paste a workout as your coach wrote it ("3 x 4 min at 90% MAP, 6 min easy between") and it becomes a timed interval queue with an RPE target per step. Write "erg" in a step to ride that step in ERG mode.
- **Ride view:** full screen, large numbers, readable from the saddle (press **V**).
- **.FIT export** for Strava, Intervals.icu and others, plus **automatic Strava upload** (see below).
- **Crash-safe:** the ride is autosaved every 10 seconds and can be restored after a reload.

## Requirements

- **Chrome or Edge** on a computer or Android phone. Safari, Firefox, iPhone and iPad don't support Web Bluetooth.
- A Bluetooth smart trainer (FTMS or Tacx FE-C over BLE). Optional: Zwift Click, Bluetooth heart rate monitor.
- Tested with a Tacx Neo 2T, Zwift Click and a BLE heart rate strap. Other trainers should work but are less tested.

To try it without hardware, open `sprintshift.html?demo` and press **Start Demo Trainer**.

## Strava upload

SprintShift uploads through **your own free Strava API app**, so it needs no server and no SprintShift account.

1. Create an app at [strava.com/settings/api](https://www.strava.com/settings/api). Any name and website will do (the name can't contain "Strava").
2. Set **Authorization Callback Domain** to the address you open SprintShift from, for example `kaplumbaja.github.io`. For `localhost` nothing needs to be set.
3. In SprintShift's **Strava** card, press **Set up**, paste the Client ID and Client Secret, then **Save & connect**.

Rides of 2 minutes or longer upload when they end, titled "SprintShift workout: *workout name*". Your Strava app details and sign-in are stored only in your browser and are sent only to Strava.

SprintShift isn't affiliated with or endorsed by Strava.

## Privacy

Everything stays in your browser: settings, saved workouts, rides and Strava sign-in (localStorage). The page sends nothing to the site that hosts it. The only outside requests are Google Fonts and, if you connect it, Strava.

## Running it locally

Opening `sprintshift.html` as a file works for riding and .FIT export. Strava sign-in needs a web address, so serve the folder:

```sh
python3 -m http.server 8000
```

and open http://localhost:8000/sprintshift.html.

## Development

The app is one file, `sprintshift.html`, with no runtime dependencies. Dev tools live in `tools/`:

```sh
cd tools
npm install   # first time only
npm test      # parser, Zwift Click gestures, Strava helpers, .FIT checked with Garmin's FIT SDK
```

