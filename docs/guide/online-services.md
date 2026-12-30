# Online services

Look up callsigns, upload contacts, and bring back your confirmations. Everything here is optional: no
logbook gets your contacts until you upload them, or set up Sync to.

## Add an account

1. Open **Settings → Accounts** and press **Add…**
2. Choose the service, and type your sign-in. The **i** on its card says where to find a key or token.
3. Press **Test Sign-In**, then **Add Account**.

<img src="images/settings-accounts.png" width="640" alt="Settings, Accounts: QRZ.com, HamQTH, LoTW, QRZ.com Logbook, Club Log and eQSL, each with what it is used for">

*The labels under each name say what ADIF Lint does with it.*

Passwords and keys are kept in your macOS Keychain, never in a file. An account's switch stops it being used without
removing it.

## Which service does what

| Service | Upload | Download | You need |
|---|---|---|---|
| **LoTW** | Yes, through TQSL | Contacts and confirmations | Your LoTW login, and TQSL for uploads |
| **QRZ.com Logbook** | Yes | Contacts and confirmations, for subscribers | Your logbook's API key |
| **eQSL** | Yes | Confirmations | Your username and password |
| **Club Log** | Yes | No | A token from Club Log's Settings → API |
| **World Radio League** | Yes | No | An API key |
| **HRDLog.net** | Yes | No | Your callsign and upload code |
| **HamQTH** | Yes | No | Your username and password |
| **eQSL.info**, **DxQSO** | Yes | Your contacts | An API key or tokens |
| **ClubsOTA** | Your activations | No | A token |
| **Wavelog** | Yes | No | Your Wavelog's address and a key |
| **QRZCQ** | Yes | No | Your callsign and upload key |

**eQSL.info** is a different service from eQSL, which is at eQSL.cc.

## Upload contacts

Choose **Uploads & Confirmations...** from the ADIF Lint menu.

![Uploads & Confirmations: twelve log sites, each with the contacts waiting, uploaded and confirmed, and the last upload and download](images/uploads.png)

*Orange has contacts waiting. Green is up to date.*

1. Double-click a service. Its window lists the contacts it doesn't have yet.
2. Untick any you don't want to send. Red ones can't be sent, and the row says why.
3. Press **Upload**.

Each contact the service accepts is marked in your log with the date, so it isn't sent twice. If you change an uploaded
contact later, QRZ.com, Club Log, HRDLog.net and HamQTH are sent the correction next time.

### LoTW

LoTW needs ARRL's TQSL on your Mac, with your certificate. Choose your **Station Location** in the window. ADIF Lint
compares it with each contact first, and lists any that TQSL would refuse, with the field that disagrees.

### Automatically

To send each new contact by itself, set up [Sync](programs-and-sync.md#sync).

## Download confirmations

1. In **Uploads & Confirmations**, choose LoTW, QRZ.com Logbook or eQSL.
2. Press **Download…**, then **Download** in the window that opens.
3. Look through the list, and press **Apply … Changes**.

![Import from LoTW: sixteen contacts to update with their confirmations and one to add, each listed before anything changes](images/import-lotw.png)

*"Update" adds a confirmation to a contact you have. "Add" is a contact your log didn't have.*

Contacts are matched as LoTW does: the same call and band, a mode of the same kind, and times within 30 minutes. Your own
values are kept; only what is missing is added.

Your confirmed contacts then turn green on the [World Map](world-map.md#where-youve-worked), and count in
[Awards](logbook.md#awards).

## Look up callsigns

Add **QRZ.com** or **HamQTH** in Accounts, then choose it beside **Look up** in the QSO panel. Names, towns and grids fill in
as you type a call. With both, the first in the Accounts list is used: drag the other above it to change that.

HamQTH is free. QRZ.com needs its XML subscription for grids and counties.

To fill in contacts you already have, use [Enrich](logbook.md#fill-in-whats-missing).

## Working offline

**Offline Mode**, in the toolbar and in **Settings → General**, stops every request at once: lookups, spots, uploads and
downloads. Everything that works on your own files carries on. Sync's contacts wait, and go when you turn it off.

[Privacy and network](../reference/privacy-and-network.md) lists every service, when it is asked, and what is sent.

## Good to know

- **"No account" though you added one.** Its switch is off, or its sign-in was never saved. Open its card in Accounts.
- **Several callsigns?** QRZ.com Logbook and LoTW take an account for each. The contact's own callsign decides which one is
  used.
- **LoTW confirmed a contact you can't find.** Choose **All your QSOs** in the download window: the contact may be outside
  this log's dates.

Each service in detail: [uploads](../reference/uploads.md), [imports](../reference/import-and-export.md) and
[awards](../reference/awards.md).
