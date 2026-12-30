# Activations

Activate a park or a summit for POTA, WWFF or SOTA. ADIF Lint fills in the program's fields, counts your contacts toward
the goal, and writes the files to send in. It all works with no signal.

![The Activation view during a POTA activation: 8 of 10 contacts made, the next station looked up and shown on a small map](images/activation.png)

*The Activation view, **⌘4**: the QSO panel at the left, and the station you're working, your log and the spots at the
right.*

## Before you go

While you still have a connection:

1. Download the [offline map and park list](world-map.md#offline-maps) for where you're going.
2. Make a [station profile](settings.md#station-profiles) for your portable rig, antenna and power.
3. Look up nothing by hand: country data is built in, and works offline.

## Start

1. Choose **Plugins → ADIF Lint → Start Activation...**
2. Choose the program, and type the park. For POTA you can type part of its name.
3. For a two-fer, type both parks with a comma between them.
4. Choose your station profile.
5. Press **Start**.

<img src="images/start-activation.png" width="720" alt="Start Activation: POTA with two parks, the Portable profile, and the new log's name">

*The log is named as the program asks. A file that is already there is opened, not replaced.*

## Log

Type the call and press **Return**, as always. Every contact gets your park, your call and your station's fields. The line
at the top of the QSO panel counts toward the goal: "US-1000 today: 8 of 10".

The toolbar has what you need in the field:

| Button | Does |
|---|---|
| **CW**, **Phone**, **Data**, **All** | Sets the QSO panel's mode, and shows only its spots |
| **Spot Myself** | Opens pota.app, ready for you to spot yourself. With a ClubsOTA account, spots you there too |
| **Park-to-Park** | Shows other activators, the parks you haven't hunted first |
| **Offline** | Stops every request, for when there is no signal |
| **Night** | Turns everything red on black, to save your night vision |

**Spot Myself** needs your frequency in the QSO panel first. Working another activator? Put their park in **Their park**
or **Their reference**, and it counts as park to park.

## Finish

Choose **Start Activation...** again and press **Finish…**. ADIF Lint checks the log, then writes one file for each park
and UTC day, named as the program asks. For POTA, **Open pota.app Uploads** opens the page to upload them.

| Program | The goal | Send the files to |
|---|---|---|
| **POTA** | 10 contacts from one park in one UTC day | pota.app |
| **WWFF** | 44 contacts from one reference, over all your visits | Your national log manager |
| **SOTA** | 1 contact to activate, 4 stations for the points | SOTA's database |

## Count past activations

**Activation Tracker...** counts every activation in a log by its program's own rule, leaves out the repeats that don't
count, and says how many more you need.

![Activation Tracker: one visit to US-1000 with 14 contacts done, and another with 8, two more to activate](images/activation-tracker.png)

**Export Logs…** writes the files for any of them again.

## Good to know

- **A POTA day is a UTC day.** In the Americas it can end in the middle of an evening activation. Contacts after 0000 UTC
  count toward the next one, and go in a file of their own.
- **A phone's hotspot** is enough for spots. Turn on **Slow Network Connection** in **Settings → General** to save data.
- **After a trip without signal**, turn **Offline** off. Anything [Sync](programs-and-sync.md#sync) was holding is sent
  then.

Every rule and file name is in the [reference](../reference/profiles-and-activations.md).
