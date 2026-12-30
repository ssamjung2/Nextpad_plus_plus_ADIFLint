# Contests and Field Day: reference

For the everyday version, see the guide: [Operating and hunting](../guide/operating.md).

**Contest…** in the QSO panel, or **Start Contest...** on the menu (which first opens the Operating
view in its Log Focus layout: the log over QSO Details, the QSO panel beside them), chooses a contest and
starts it:

- **ARRL Field Day:** type your exchange, class and section, such as `1D IL`. The QSO panel then
  asks for the other station's **CLASS** and **ARRL_SECT** and writes, with each QSO,
  CONTEST_ID `ARRL-FIELD-DAY`, your exchange in STX_STRING, your section in MY_ARRL_SECT
  and theirs in SRX_STRING (`3A EMA`). A DX station sends `DX`, which goes into SRX_STRING
  only, since it isn't an ARRL section. A station counts once per band and mode, the modes
  being CW, Phone and Digital ([ARRL Field Day rules](https://www.arrl.org/field-day-rules),
  revised 2026-03-01), and the QSO panel warns of a repeat by that rule. It also warns of a QSO on
  a band Field Day doesn't count (it counts 160, 80, 40, 20, 15 and 10 m and 6 m and up) or
  through a repeater (PROP_MODE `RPT`).
- **Winter Field Day:** the same with your class, category and section (`2O IL`): the number
  of transmitters, then H, I, O or M, and MX or DX stand for Mexico and elsewhere. The QSO panel
  warns of a QSO on 12, 17, 30 or 60 m, in a WSJT mode (FT8, FT4, FST4, Q65, JT65, MSK144 and
  the others the rules list), or through a repeater, satellite or the internet (PROP_MODE
  `RPT`, `SAT`, `ECH`, `INTERNET`, `IRL`)
  ([Winter Field Day 2027 rules](https://winterfieldday.org/sop.php), for January 23–24, 2027).
- **Serial numbers:** an optional CONTEST_ID (such as `CQ-WPX-SSB`); the QSO panel asks for the
  received **SRX** and writes STX, counting up from the log's highest for that contest.
- **A contest by its rules:** CQ World Wide DX (SSB, CW, RTTY), CQ WPX (SSB, CW, RTTY), ARRL
  International DX (CW, SSB), IARU HF World Championship, ARRL November Sweepstakes (CW, SSB),
  North American QSO Party (CW, SSB, RTTY), North American Sprint (CW, SSB, RTTY), the ARRL
  10-Meter and 160-Meter Contests, and a state QSO party. Type your part of the exchange (your
  CQ zone for CQ WW, `A 72 IL` for Sweepstakes, your name and state for NAQP; nothing for
  WPX), and the QSO panel asks for theirs (CQZ, SRX, PRECEDENCE, CHECK, ARRL_SECT, NAME, STATE...)
  and checks it (a CQ zone is 1 to 40, a check two digits). Each QSO gets the contest's
  CONTEST_ID, your fields (MY_CQ_ZONE, MY_ARRL_SECT, MY_NAME...), a serial number counting up
  where the contest sends one, and the exchange's words in STX_STRING and SRX_STRING. The QSO panel
  warns of a duplicate by the contest's own rule (once per band for CQ WW and NAQP, per band and
  mode for IARU, once in the contest for Sweepstakes, per mode for ARRL 10 m) and of a band or
  mode the contest doesn't count. The window shows its bands, what to keep in mind (the
  Sprint's QSY rule, WPX's double points on the low bands...) and where its rules were read.
  - **ARRL DX** asks a W/VE station for the DX station's power and a DX station for the
    state; a power such as `KW` stays in SRX_STRING (RX_PWR is a number).
  - **ARRL 10 m:** DX stations leave their exchange empty and send serial numbers; a DX
    station's serial typed where the state goes is written as SRX.
  - **A state QSO party:** parties differ, so give the party's own CONTEST_ID (such as
    `IL QSO Party` or `CA-QSO-PARTY`) and your county or state as the sponsor lists them; their
    county or state goes into SRX_STRING. A party that sends serial numbers: use **Serial
    numbers**.

The rules were read on 2026-10-25 from the organisers' own pages (cqww.com, cqwpx.com,
contests.arrl.org, ncjweb.com, ssbsprint.com); check the current rules before a contest.

The window lists this log's contest QSOs per band and mode. **Stop** ends it, as **End Contest** does in the
Contest menu of the Operating and Activation views' toolbars, and the QSO panel stops carrying the contest's fields. **Export... → Cabrillo** writes Field Day QSO lines
without reports, class and section as separate words (`W1AW 2A CT K1ABC 3A EMA`), and a known
contest's lines with its exchange's words in order: `KW9D 12 A 72 IL W1AW 34 B 85 EMA` for
Sweepstakes (no reports), `KW9D 59 4 DL1ABC 59 14` for CQ WW.
