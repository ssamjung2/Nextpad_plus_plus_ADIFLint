# Command line

`adiflint` runs the same checks without the editor:

```bash
build/adiflint examples/try-me.adi
```

Output is `file:line:column: severity: message [code]`. The exit status is 1 when there
are errors, 2 when an option is wrong, a file can't be read or written, or a tool can't run
on the file, and 0 otherwise. The code (`mode-is-submode`, `date-format`, `freq-band`…) names the kind
of problem, for scripts.

An ADX file (`.adx`, or any file that starts as XML) is checked against its version's
schemas and ADIF Lint's rules; the summary counts them apart ("ADIF 3.1.8 schemas: 0
error(s)… ADIF Lint: 2 error(s)…"), and the schema's findings have codes that are `xml` or
start with `adx-` or `schema` (`schema-export`, for one). The options that write a file work on ADI files only.

| Option | Does |
|---|---|
| `--fix OUT` | Write a copy with corrected lengths |
| `--fix-all OUT` | Write a copy with corrected lengths and every known repair (Check Log's); exit 1 if errors are left |
| `--reformat records\|fields OUT` | Write a copy with one record (or field) per line |
| `--adif VERSION` | Check against an older ADIF version (3.0.2 to 3.1.7), and write it as ADIF_VER |
| `--adif file` | Check each file against the version its ADIF_VER declares |
| `--chars` | Count lengths in characters instead of bytes |
| `--quiet` | Show errors only |
| `--sort OUT` | Write a copy sorted by date and time |
| `--sort-by KEYS OUT` | Write a copy sorted by fields, e.g. `BAND,CALL:desc,QSO_DATE` |
| `--field-order FIELDS OUT` | Write a copy with every record's fields in this order, e.g. `CALL,QSO_DATE,TIME_ON` |
| `--dedupe OUT` | Write a copy without repeated QSOs (the same CALL, band and mode within 2 minutes) |
| `--csv OUT` | Write the log as CSV |
| `--from-csv OUT` | The input is a CSV file: write it as an ADIF log |
| `--summary` | Print the Log Summary |
| `--cabrillo OUT --contest ID --call CALL` | Write a Cabrillo 3.0 log |
| `--export pota\|wwff\|sota DIR [--call CALL]` | Write the activation upload files into DIR |

The log tools work on one file and never change it.

