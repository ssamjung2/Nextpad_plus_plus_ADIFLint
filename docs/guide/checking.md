# Checking and repairing

A log can look right and still be wrong. In ADIF every field says how long it is, so changing `<CALL:4>W1AW` to `W1AW/P`
without changing the 4 cuts the call short. Most programs never tell you; the contact is simply rejected, or logged wrong.
ADIF Lint checks your log against every rule of ADIF 3.1.8, and repairs what it can.

## As you type

ADIF Lint marks problems in `.adi`, `.adif` and `.adx` files:

- **Red** is an error: the file breaks a rule.
- **Orange** is a warning: it is allowed, but likely to cause trouble.
- **Blue** is a note.

Rest the pointer on a mark to read what is wrong. **Next Problem** and **Previous Problem**, in the ADIF Lint menu, go from
one to the next.

ADIF Lint also helps you type. After `<` it lists the field names, then the values a field may have, and it fills in the
length. Turn any of this off in **Settings → Editor**.

## Repair a whole log

1. Choose **Plugins → ADIF Lint → Check Log...**
2. If any lengths are wrong, press **Fix Field Lengths** first.
3. Look through the list. The problems that have a repair are ticked.
4. Untick any you don't want, then press **Repair … Ticked**.
5. Check what is left. Those need you to decide.

![Check Log on a file of deliberate mistakes: each problem with its line and field, and a repair where there is one](images/check-log.png)

*Click a row to go to it in the log. The same problem in many contacts is one row.*

All the repairs together are one undo step.

### What it can repair

| Problem | Becomes |
|---|---|
| A wrong length: `<CALL:4>W1AW/P` | `<CALL:6>W1AW/P` |
| A submode logged as the mode: `USB`, `FT4` | `SSB` with `USB`, `MFSK` with `FT4` |
| A date or time typed for people: `2026-10-06`, `22:30` | `20261006`, `2230` |
| A frequency in kHz: `14074` | `14.074` |
| A frequency but no band, which POTA needs | The band added |
| A call or state in small letters | Capitals |
| A satellite's name without the satellite mode, which LoTW needs | `PROP_MODE` `SAT` added |
| Power with a unit: `30W`, `1.5kW` | `30`, `1500` |
| "none" or "n/a" where a value belongs | The field removed |
| The same field twice, with the same value | One copy removed |
| A retired state code, or a county spelt another way | ADIF's current one |

### What needs you

Some problems have no safe repair: a contact dated in the future, a field given twice with different values, or a value that
could mean several things. ADIF Lint explains them and leaves them to you.

## Other tools

- **Record Panel** shows the contact at the caret as a table beside the text. Edit a value there and its length follows.
  Turn it on in **Settings → Editor**.
- **Reformat Log**, in the menu's **Edit & Transform**, puts one contact, or one field, on each line. Your data doesn't
  change.
- **Older versions of ADIF.** If a program needs one, choose it beside **Check against** in Check Log. Anything newer is
  then marked.
- **From a terminal**, the [`adiflint` command](../reference/command-line.md) runs the same checks and repairs.

## Good to know

- **ADX files** are checked but not changed: the repairs work on ADI files only.
- **Accented letters.** ADI files are plain ASCII. If a program wrote `Jürg` and counted letters instead of bytes, turn on
  **Count lengths in characters** in **Settings → Editor**.
- **Check every log you open.** Turn on **Check the log when a file opens** in **Settings → Linting**.

In full: [the reference](../reference/checking.md), [every rule](../RULES.md) with an example, and
[ADIF conformance](../ADIF_CONFORMANCE.md), which says how they are tested.
